# Production deployment — branch scoped RLS and private evidence buckets

**Deployed on 2026-10-23.** See [production deployment record](PRODUCTION_MIGRATIONS_2026-10-23.md) for the committed chain, Edge Function, validation and remaining setup. The prepared plan below is retained as historical context.

Originally prepared on 2026-10-22. This file is
the deployment record template and the verification plan for
`supabase/migrations/20261022_branch_scoped_rls.sql`.

> **Original prepared-only plan (superseded by the deployment record above).** The implementation includes a
> service-only PIN verifier, the `tablet-login` session issuer, atomic business
> RPCs, and shift recovery. Deploy these together only after rehearsing the
> complete sequence on a staging clone. Local checks are documented in
> [Local functional testing](LOCAL_FUNCTIONAL_TESTING.md).

## What the migration changes

- Drops the `ajadico full access` catch-all policy (`using (true) with
  check (true)`) that `backend_bootstrap.sql` Section 8 creates on 26 tables,
  and replaces it with branch scoped policies:
  - `verified_read` — `for select to authenticated`
  - `verified_insert` / `verified_update` — additionally require the actor's
    role to be one of the roles allowed to write that table.
- Revokes `delete` on every table (the app never deletes business rows).
- Takes the six evidence buckets off public read (`public = false`) and scopes
  every storage policy to the branch that owns the object folder.
- Adds the helper functions the policies depend on: `app_current_profile`,
  `app_user_can_access_station`, `app_branch_matches`,
  `app_storage_branch_matches`.
- Retires the public entry point of `app_add_credit_outstanding` (a balance
  delta RPC with no transaction identity) and revokes the old anonymous
  `attendant_pin_login` endpoint. The new PIN verifier is callable by the
  service role only and applies server-side lockouts.

`supabase/backend_bootstrap.sql` was aligned with the hardened posture as well
(Section 7 now creates private buckets). The bootstrap still creates the
development catch-all policy, so the migration remains mandatory before any
production deployment.

## How the branch is proven

One proof is accepted, and it is the strong one:

1. **The signed in profile.** Managers and directors authenticate with an
   email OTP and carry a real session; `auth.uid()` resolves to
   `profiles.auth_user_id`. A director profile with `station_id IS NULL` keeps
   company wide access; a branch manager, cashier or attendant only ever
   reaches their own branch.

`SupabaseRepository.setRequestStation` still stamps `x-ajadico-station` (code)
and `x-ajadico-station-id` (uuid) on every PostgREST and Storage request, and
`snapshotForAuthenticatedSession` carries the same stamp into the frozen replay
client, but **the headers are context only** — no policy grants access on the
strength of a client supplied header.

## Deployment gate (blocking)

Every one of these must be true before the migration is executed:

1. Management profiles have verified Auth mappings. The deployed `tablet-login`
   function must successfully issue a matching staff session after verifying a
   PIN; it links an unlinked attendant/cashier using its service credential.
2. Apply prerequisites and `20261022` through `20261025` together on staging,
   deploy `tablet-login` with `verify_jwt = false`, and install the matching app.
   Keep the service role key exclusively in the edge runtime.
3. Reconcile historical credit balances and ambiguous salary identities. Legacy
   absolute stock queue items are retained for review rather than replayed.
4. Rehearse staff sign-in, two devices, token expiry, network loss, restart,
   evidence retrieval, midnight rollover, cash audit and bank confirmation.
5. Resolve every migration NOTICE and ambiguous historical meter mapping before
   any production rollout. Do not rerun the permissive bootstrap in production.

## Prerequisites

- Evidence objects are stored as `<station-uuid>/<date>/<file>`
  (`CameraCompressionService.uploadEvidence`), so the first path segment is the
  branch uuid that the storage policies match against.

## Preflight

Run read-only queries and record the output:

```sql
-- 1. The policies that will be dropped.
select tablename, policyname, cmd, qual, with_check
  from pg_policies
 where schemaname = 'public' and policyname = 'ajadico full access'
 order by tablename;

-- 2. The buckets that will stop being public.
select id, public from storage.buckets
 where id in ('remittance-evidence','delivery-waybills','expense-receipts',
              'bank-teller-slips','calibration-evidence','credit-requisitions');

-- 3. Evidence objects whose folder is not a station uuid (they would become
--    unreadable once the folder scoped policies apply).
select bucket_id, name from storage.objects
 where bucket_id in ('remittance-evidence','delivery-waybills','expense-receipts',
                     'bank-teller-slips','calibration-evidence','credit-requisitions')
   and (storage.foldername(name))[1] !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';

-- 4. Columns the policies depend on. A missing column makes the migration
--    degrade that table to a director-only view (the transaction still
--    commits, and a NOTICE names the table).
select table_name, column_name from information_schema.columns
 where table_schema = 'public'
   and (table_name, column_name) in (
     ('nozzles','pump_id'), ('pumps','station_id'), ('tank_dips','tank_id'),
     ('tanks','code'), ('tanks','station_id'), ('tank_deliveries','tank_code'),
     ('fuel_returns','tank_id'), ('app_notifications','station_id'),
     ('credit_sales','shift_id'), ('shifts','station_id'),
     ('branch_expenses','station_id'), ('attendant_shortages','station_name'),
     ('attendant_salary_adjustments','station'));

-- 5. Row counts that must not change (the migration only rewrites policies).
select 'stations' as t, count(*) from stations
union all select 'shifts', count(*) from shifts
union all select 'remittances', count(*) from remittances
union all select 'credit_sales', count(*) from credit_sales
union all select 'daily_cash_counts', count(*) from daily_cash_counts
union all select 'branch_expenses', count(*) from branch_expenses;
```

Query 3 must return zero rows, or the affected objects must be migrated into
`<station-uuid>/<date>/<file>` folders first. Every table listed in query 4 must
be present, otherwise the operator must expect the degraded view for it.

## Execution

- Run the whole file in one transaction in the Supabase SQL Editor (the file
  opens and commits its own transaction).
- Record the query id, the exact file SHA-256 and the preflight output.
- The migration is idempotent: `create or replace function`,
  `drop policy if exists` and `create policy` can be re-run safely.
- Watch the notices. `branch scoped policy for <table> degraded to
  director-only view` means a dependency column is missing and that table must
  be fixed before the branch goes live.

## Post-commit verification

```sql
-- The catch-all is gone.
select count(*) from pg_policies
 where schemaname = 'public' and policyname = 'ajadico full access';  -- 0

-- Every business table is covered by the new policies.
select tablename, policyname, cmd from pg_policies
 where schemaname = 'public'
   and policyname in ('verified_read','verified_insert','verified_update')
 order by tablename;

-- The buckets are private.
select id, public from storage.buckets where id like '%evidence%'
    or id in ('delivery-waybills','expense-receipts','bank-teller-slips',
              'credit-requisitions');  -- public = false everywhere

-- The row counts are unchanged.
```

Then, from the deployed build:

- A signed in branch manager sees only their own branch; a director sees the
  whole company.
- A branch tablet reads only its own `branch_expenses`, `remittances`,
  `interim_cash_drops`, `shift_pos_transactions` and `daily_cash_counts`.
- A branch tablet cannot read another branch's rows, and cannot sign another
  branch's evidence object.
- Evidence upload and 300 second signed URL preview still work.

## Rollback

```sql
-- One drop per table for verified_read / verified_insert / verified_update.
-- One create per table for the development catch-all.
create policy "ajadico full access" on public.stations
  for all to anon, authenticated using (true) with check (true);
update storage.buckets set public = true
 where id in ('remittance-evidence','delivery-waybills','expense-receipts',
              'bank-teller-slips','calibration-evidence','credit-requisitions');
```

Rollback restores the previous (development) posture. It is not a safe end
state for a production deployment.

## Remaining gates

The migration has not been executed. The staff Auth session path (deployment
gate 2), authenticated multi-branch isolation tests, kiosk verification on a
real device, the full real-device shift reconciliation and the enrolment of
every attendant profile are still outstanding. This file records the plan for a
schema change; it is not a declaration of production readiness.
