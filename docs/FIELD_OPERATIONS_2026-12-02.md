# Field operations and forecourt wording — 2 December 2026

Implemented locally. Not deployed to production.

## Behaviour

- **Pump prices.** A branch manager can change prices for their own station; a director can change prices for any station. The server rejects managers at other stations, sets the start time itself (a queued or edited client time cannot backdate a price) and records who made the change as `Name (role)` in `fuel_prices.authorised_by`.
- **Requisition slips.** Each credit customer has `requires_requisition_slip` (default on, so existing customers keep the current rule). Only a director can switch it, from Credit customers or when adding the customer. Attendants see the slip photo as required or optional for the chosen customer. The server refuses a credit sale without a slip photo for a customer who needs one.
- **Daily dip check.** Each daily dip is compared with the previous dip on that tank:
  `expected = previous dip + (calculated stock now − calculated stock at the previous dip)`.
  Calculated stock moves only through recorded closing readings, deliveries, returns and supply switches, so the formula covers sales and deliveries between dips. Example: dip 43,250 L, 250 L sold, next dip 42,950 L → expected 43,000 L, short by 50 L. A difference beyond 20 L either way is flagged on the dip screen, in the manager's notifications, in "Needs attention" and in company reports. The first dip on a tank has no comparison. Delivery dips stay on Receive delivery and are not part of this chain. Sales from a shift that has not submitted closing readings are not yet in calculated stock, so dip before shifts open or after handovers.
- **Wording.** Standard forecourt vocabulary on screens: cash drop, close my shift, shortage/excess, pump test & company use, bank lodgement, short-landing, opening/closing reading, sentence case, no supervisor references, and "director" rather than a person's name.

## Database

Apply `supabase/migrations/20261202120000_manager_prices_credit_slips_dip_checks.sql` after `20261103151630`. It is additive and safe to re-apply: new price write policies and stamping trigger, the customer column and its director guard, the credit-sale slip trigger, four nullable dip-check columns on `tank_dips`, and a replacement `app_record_tank_dip` (still manager-only).

Deploy the migration and the matching app together. An older app can still save dips and prices against the new database; an older database will reject the new app's `requires_requisition_slip` field.

## Validation

- `node scripts/test_field_operations_database.mjs`: 5 isolated PGlite scenarios (manager price boundary, server-stamped price author and time, director-only slip setting, slip enforcement, dip-to-dip expectation including a delivery and an idempotent retry). Added to the operational regressions workflow.
- Existing database scripts: 36 + 14 + 9 + 9 scenarios pass.
- Flutter: 108 tests pass; analyzer clean. New `test/credit_requisition_test.dart`, manager price tests in `test/role_guard_test.dart`, dip-check assertions in `test/manager_workspace_test.dart`.
- Not checked on a real device or in a browser.
