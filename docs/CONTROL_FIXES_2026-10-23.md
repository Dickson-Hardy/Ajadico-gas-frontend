# Control and backend fixes

23 October 2026. Changes apply to the current source checkout. The pending backend migrations and updated `tablet-login` Edge Function have now been deployed to production; see [deployment and verification record](PRODUCTION_MIGRATIONS_2026-10-23.md). Matching app distribution remains outstanding.

## Changes

- Cash-drop acknowledgement now requires an actual returned backend row before marking cash received. A failed/offline acknowledgement leaves the drop pending. Session changes during the request cannot update the next user's workspace.
- Station/tank interlock settings update locally only after server success. Tank updates are scoped to station and tank code, including for directors who can access several branches. Zero-row responses are treated as failure.
- Tank changeover uses `app_record_tank_changeover`, one database transaction for the audit, every pump route/meter and both physical tank measurements. It validates the complete pump set, branch, products, tank flags, capacities and non-decreasing finite meters before writes. A stable form request ID makes a lost-response retry idempotent; conflicting reuse is rejected.
- Final verification enforces pending-drop, payment-evidence, adjustment and variance-explanation checks in application state and a database trigger. Drop checks are scoped to the actual shift. Audit section checkboxes remain per-review UI confirmations.
- Price changes reject blank, invalid and decreasing cutoffs instead of substituting opening readings. The unsaved-meter indicator now correctly detects changes.
- Closing-readings success opens remittance from both navigation entry points. The workspace interaction test now asserts that transition directly.
- Company readiness checks database capabilities and a live `tablet-login` health response. A checked SQL contract alone cannot claim that the Edge Function is deployed. A successful health check is service availability, not certification of tablet enrollment, OTP delivery or operational launch readiness.
- Evidence removal cancels unsent image uploads and durably queues Storage deletion. Abandoning a form queues its draft cleanup; changing wizard steps retains photos. Cleanup is scoped to the originating user/station. Database policies prevent deleting referenced evidence or another staff member's draft. The client requires the new cleanup RPC before attempting Storage removal, so an older permissive backend cannot silently bypass that protection.
- CSV/summary controls now say “Copy” where their action copies text. Financial navigation says “Station Financial Overview”; reports retain their existing selected-station/loaded-record scope and explicit unavailable-profit values.
- Cash reconciliation tests pin their business date and clear it afterwards. Existing cashier tests now assert that an offline acknowledgement fails rather than relying on the old defect.

## Required backend rollout

The backend deployment below is complete on production. Retain the remaining device, account setup and app release checks; the deployment record above supersedes the prepared-only status.

1. Apply existing prerequisites through `20261025_shift_recovery.sql` to a staging clone using the established migration procedure.
2. Apply [20261026_control_integrity.sql](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/supabase/migrations/20261026_control_integrity.sql).
3. Deploy the updated `supabase/functions/tablet-login` function with its existing server-side environment and configuration.
4. Test staff PIN login, management OTP, readiness refresh, cash acknowledgement, missing-evidence verification rejection, a two-pump changeover and draft photo removal against staging. Check Storage bytes as well as database metadata. Then release the matching app build through the normal deployment process.

The application fails closed when the new changeover or cleanup RPC is missing. Existing retained evidence is not scheduled for bulk deletion. Old abandoned files without the new actor folder are not automatically reassigned or removed; historical storage cleanup requires reconciliation.

## Intentional boundaries

Bank confirmation remains a human review of a credit alert; configuration switches do not operate physical equipment; payroll settlement records do not initiate salary transfers. These are not broken backend links. Adding those integrations or a complete inventory-cost accounting system would require separate product requirements and provider setup. Profit continues to show “Unavailable” rather than fabricating a number.

Notification read flags are local to the current notification feed, and checklist ticks are local to the active review. They are not represented as durable cross-device audit records. Backend verification gates apply independently of those ticks.

## Validation

All backend scenarios run against an isolated in-memory PostgreSQL instance, not production. Hosted email/Auth/Storage behavior and physical Android acceptance still require staging validation.

- Full Flutter suite: **53 passed** (the former two cash failures now pass).
- After the final atomic cleanup edit, the focused control/outbox/session/recovery suite: **18 passed**, including a simulated failed local queue write that retains selected image bytes and leaves no deletion behind.
- Database migration/transaction suite: **28 passed**, including partial-write rollback, idempotent changeover retries, stale-routing rejection, final verification gates and protected draft cleanup.
- Tablet-login handler: **6 passed**, including positive/negative/failing health probes.
- Updated Edge Function: Deno type check passed.
- Flutter static analysis: passed; the final rerun is reported in the chat.

Commands: `flutter test --no-pub --no-test-assets --reporter expanded`, `node scripts/test_database.mjs`, `node --test scripts/tablet_login.test.mjs`, `npm exec --offline --package=deno@2.9.6 -- deno check supabase/functions/tablet-login/index.ts`, and `flutter analyze --no-pub`.
