# Local functional validation

21 October 2026, Africa/Lagos. Production was not modified or used for test transactions.

## Changes prepared

- Verified staff sessions for tablet PIN sign-in, with a service-only verifier and server lockouts.
- Branch permissions based on the linked active identity; station headers provide context only.
- Atomic credit sales, repayments, deliveries, dip observations and payroll settlements.
- Stable transaction identities, duplicate-response retries, and rollback of partial failures.
- Shift resume across login/restart, independent staff shifts, preserved meter drafts and tariff intervals.
- UUID restoration for historical meter assignments where branch/number resolves uniquely. Ambiguous rows stop migration.
- Awaited outbox persistence, transient-error retry handling and ordering behind failed parent transactions.
- Lagos cash business days, prior-count opening float, overnight drop reconciliation and cash repayments in safe totals.
- Correct tank product payloads and a configurable credit limit during customer creation.

## Reproduce checks

Latest local results: 47 Flutter tests, 21 database scenarios, 5 PIN endpoint tests, and 4 Python build-configuration tests passed. Flutter analysis, the edge TypeScript check, and the debug web build passed.

```powershell
flutter analyze --no-pub
flutter test --no-pub --no-test-assets --reporter expanded
python -m unittest discover -s scripts -p 'test_*.py'
npm install --prefix .dart_tool/sql-runtime @electric-sql/pglite@0.5.11
node scripts/test_database.mjs
node --test scripts/tablet_login.test.mjs
npm exec --yes --package=deno@2.9.6 -- deno check supabase/functions/tablet-login/index.ts
flutter build web --debug --no-pub --no-wasm-dry-run
```

The database harness creates an in-memory PostgreSQL instance, applies schema/bootstrap and prepared migrations, installs the legacy unconditional policies, and tests authorization plus transaction behavior. It does not connect to a Supabase project. It substitutes native UUID generation for extension installation and emulates `auth.uid()` using a request setting; it does not implement GoTrue, JWT signature verification, PostgREST, Storage signing or hosted email infrastructure.

The PIN endpoint tests use injected authentication dependencies. The actual Supabase SDK wrapper is type-checked separately. PIN hash conversion and bcrypt verification require separate staging checks; fixtures exercise the SHA-256 path. A hosted PIN-to-session round trip remains a staging acceptance requirement.

## Staging rollout

1. Take a recoverable database snapshot and prepare a staging clone with private test evidence. Do not run the legacy bootstrap against production.
2. Review existing migration history. Apply missing prerequisites in order: delivery evidence, operational policy, shift adjustments, company onboarding, named pumps and PIN hashes. Then apply `20261022` through `20261025`. PostgreSQL 17 or newer is required by the generated-column migrations.
3. Deploy `supabase/functions/tablet-login` and its configuration. The service key stays in the server runtime. The app contains only the publishable key.
4. Verify management OTP and attendant/cashier PIN sessions against real Auth identities. Test an existing linked account and a newly onboarded unlinked staff member. Confirm disabled/banned staff are denied.
5. Use two devices to complete a business day: configure station/equipment/prices, open staff shifts, record cash/POS/credit, submit and amend readings, acknowledge drops, review adjustments, hand over and verify, count cash, record and confirm a deposit, receive a delivery, audit a dip, change price, and settle payroll.
6. Repeat selected writes after a lost response; interrupt connectivity and restart the app. Verify IDs, evidence, quantities, balances and cash match after refresh. Include an overnight shift.

Historical name-only payroll rows and ownerless or absolute-stock outbox entries require reconciliation. They are preserved; they are not silently reassigned or discarded. A staging test must resolve these before live operation.

## Limits of this pass

No production migration, edge deployment, release signing, physical Android device test, hosted OTP/PIN exchange, or two-device hosted acceptance was performed. A web compile proves compilation, not deployed behavior. The local suite is a regression baseline, not a claim that every real-world failure mode has been tested.
