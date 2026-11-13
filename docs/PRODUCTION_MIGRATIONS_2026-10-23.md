# Production migrations — 23 October 2026

Subsequent update: [cashier and manager sign-in](LOGIN_FIX_2026-10-23.md) adds
manager PIN access and records a fourteenth migration. Counts below describe
the original deployment before that follow-up.

Deployed to **gasstation**, project `haeakygzrnrjwphmhlkp`, main production,
PostgreSQL 17.11, following the user's request to deploy every pending migration.
The authenticated Supabase CLI executed the SQL through the Management API.

## Applied

The first eight files were applied in one transaction, following a successful
rollback rehearsal of the same SQL:

- `20261013_delivery_evidence.sql`
- `20261021_pin_hash_sha256.sql`
- `20261022_branch_scoped_rls.sql`
- `20261023113347_normalize_legacy_pin_hashes.sql`
- `20261023_atomic_operations.sql`
- `20261024_tablet_sessions.sql`
- `20261025_shift_recovery.sql`
- `20261026_control_integrity.sql`

`20261023113840_secure_staff_directory.sql` was then rehearsed and committed
separately after the security advisor identified the directory view. It moves
the permission-filtered projection into a private function and makes the public
view use caller permissions. Cashiers still receive colleague names without
private profile fields. It also pins legacy function search paths and revokes
client access to trigger functions and schema maintenance helpers.

The updated `tablet-login` Edge Function was deployed with JWT verification
disabled at the gateway, as required for initial PIN exchange. Its service-only
database verifier and session issuance remain responsible for authentication.
Live GET returned HTTP 200 with `available: true` and contract `tablet-login-v1`.

Four previously deployed migrations were verified and retained: operational
policy (13), shift adjustments (14), company onboarding (15), and named pumps
(16). They were not replayed. All 13 local SQL files are recorded with SHA-256
checksums in `deployment_history.migrations`, a private schema unavailable to
anonymous and authenticated clients.

## History and future deployments

The database previously had no Supabase CLI migration history. Two local files
also share version `20261013`. This deployment continues the established manual
SQL method, recording complete filenames instead of inventing an ambiguous CLI
history entry. **Do not run a blind `supabase db push` or replay the original
named-pump migration.** A future move to CLI history must reconcile these names
and the private deployment ledger first.

`scripts/prepare_production_migrations.mjs` prepares the original transaction;
it does not execute SQL and the transaction refuses an already populated ledger.
Generated SQL and verification outputs are under `tmp/production-*` and
`tmp/deploy-*`. They are deployment evidence, not a reusable pending-migration
detector. The separate directory follow-up is recorded in the same live ledger.

## Data preservation and validation

- Preflight found six profiles, two stations, existing pump/tank/configuration
  rows, and no shifts, meter assignments, deliveries, credit transactions or
  Storage objects. No credit reconciliation difference or ambiguous meter
  assignment was found.
- Transaction assertions compared every existing public table's original
  columns and rows before and after the first deployment. The only intentional
  profile field change was hashing legacy numeric PIN values; every resulting
  hash was checked against the expected value. Existing hashes were preserved.
  No PIN was reset, printed, or written into a deployment artifact.
- All public tables have RLS; no legacy full-access policies remain. No branch
  policy degraded to director-only because of a missing column. Evidence buckets
  are private. Anonymous legacy PIN and balance-delta RPC access is denied.
- The PIN verifier is executable only by the service role. Nine required service
  and operation RPCs exist, the review trigger is enabled, and meter assignment
  pump IDs are UUIDs.
- A separate live rollback-only permission check passed for the confirmed
  director's linked identity, readiness RPC, private staff projection, anonymous
  station directory and denial of anonymous profile/PIN verifier access. It
  simulated database request claims; it did not send a real login code or issue
  a staff session. A final readback matched all 13 recorded hashes to local files.
- Local validation passed 28 database scenarios plus the new PIN normalization
  check (leading zeros, existing hashes, repeated execution), and six Edge
  handler tests. The directory changes passed the existing cashier projection,
  branch isolation and credential exposure tests.
- Final security advisors reported **zero errors**, no mutable function search
  paths and no definer-view error. Remaining warnings cover 25 intentionally
  callable authenticated definer functions, the anonymous storage policy helper
  (which rejects unauthenticated branch access), the existing `pg_net` extension
  in public, and disabled leaked-password protection. Those configuration and
  intentional API warnings are not a claim of a clean security audit.

## Remaining operational setup

Two active manager profiles have no Auth account mapping. One linked director's
email is unconfirmed; another linked director has a confirmed email. No identity
was guessed, relinked, or created as part of this deployment. The two tablet
staff profiles can be linked by the PIN session issuer after successful sign-in.

Operational policy remains unconfigured. Company setup, actual staff PIN and
email-code sign-in, real-device/offline journeys and matching app distribution
still require operational verification. No APK was built or distributed here.
The rollback rehearsals used production transactions; no separate staging clone
was used. This record confirms backend deployment, not overall launch readiness.
