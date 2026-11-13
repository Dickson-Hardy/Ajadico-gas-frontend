# Product tank connections

The confirmed requirement is a configurable same-product tank group feeding one or more pumps/meters, with exactly one supplying tank at a time. The manager or company director/admin records switches. Attendants record readings and see the supplying tank without configuration controls.

## Implemented

- Each connected tank has a connection name scoped by station and product. Independent tanks remain supported. The UI discovers configured products and supports more than two tanks per group.
- Managers/directors can configure and remove connections between shifts. Configuration selects the tanks, pumps and one supplying tank; it is saved atomically and audited. Removing a connection preserves pump-to-tank assignments.
- During a shift, the existing changeover operation requires readings for every affected meter and both tank dips. It verifies the same station, product and connection, locks the operation, preserves retries and records the actor/time. A switch cannot move a different connection's pumps.
- Deferred database guards reject groups with pumps drawing from different tanks. Direct connected-tank rerouting must use a configuration or changeover audit from the same transaction.
- The client preserves opening/closing readings and carried tariff intervals when changing a pump's supplying tank. A routing change no longer resets the full shift's sales baseline.
- Handover stock allocation is calculated on the server from each meter's opening/closing readings and audited switch cutoffs. It supports multiple switches and tariff intervals, applies only amendment differences and preserves the original handover period against later switches or configuration. Connected-tank stock on the tablet remains at its last confirmed value until synchronisation rather than guessing a split.
- Attendant nozzle cards display the supplying tank. Manager connection forms and switch forms adapt to phones; existing screens and setup steps remain.

This records physical plumbing and valve changes; it does not remotely operate valves. Configuration is not a request to seed the example four tanks or pumps into production. No example equipment or transactions were created there.

## Backend deployment

Applied the following to the existing production project, using the migration tool and private filename/checksum ledger. All 18 local migration files now match production. Do not run a blind CLI push against the older duplicate-version migration chain.

| Migration | SHA-256 |
| --- | --- |
| `20261026180908_product_tank_connection_groups.sql` | `ba187b32c9ea48282f961dc8a89e5cf5e00bfbff39e5b394740bb5ba194dcb0e` |
| `20261026184342_switch_meter_stock_allocation.sql` | `69edd66a3f2a524a50fc959a3edcc6bb75fc22fd33aae9385f7d6ac06991b758` |
| `20261026185230_serialize_tank_switch_stock.sql` | `c5e18dbb378561de2a1de988c90255ee9abd3017e689536261605204c66d5c1f` |
| `20261026190844_preserve_handover_stock_period.sql` | `db140a29e8c247cd2647c1b359b06a70bc94a7c80265a1a9f0a33b6fc1e78543` |

The first deployment attempt lacked the ledger's required `method` value and rolled back completely; absence of the new column was verified before the corrected atomic deployment succeeded.

Readback confirmed the matching checksum, two deferred guards, RLS on the new configuration audit, no anonymous RPC execution and no authenticated direct audit inserts. The audit remained empty after deployment. Security advisors reported zero errors. Existing warnings remain; the new authenticated definer RPC is intentionally callable and enforces manager/director role and branch access inside the function.

## Verification

- 33 isolated PostgreSQL regression scenarios passed, plus the existing separate PIN-normalisation check. New scenarios use DPK to prove the connection rules are not restricted to PMS/AGO. They cover separate groups, two pumps, one source, cross-product rejection, role/branch denial, retries, audit attribution, closed-shift configuration, safe group removal, two switches with tariff intervals, amendment deltas and preservation of historical allocations after later reconfiguration.
- The full Flutter run passed 71 cases and identified two outdated dashboard-action selectors after the guided setup redesign. The corrected navigation suite passed all 10 cases. New cases cover multiple groups, a three-tank group, phone widths, attendant access and preservation of shift totals.
- Static analysis: no issues found.
- Logs: `tmp/tank-connections-database-tests.log`, `tmp/tank-connections-all-tests.log`, `tmp/tank-connections-navigation-tests.log`, `tmp/tank-connections-final-analysis.log`.

## Release 1.0.4 (build 5)

- Live website: https://ajadico-gas.pages.dev. Immutable deployment: https://ebdcc5ba.ajadico-gas.pages.dev.
- Both hosted bundles match the local `main.dart.js` SHA-256 `2bdb3e3bff3bede917793c4607eb2d0c8bd4c63c43d0cb67c10fca9e01d1315d` and serve version 1.0.4/build 5.
- Signed universal APK: `C:/Users/NEWUSER/Downloads/Ajadico-release-live-backend-20261026-195641.apk`, 65,623,331 bytes, SHA-256 `f4219064b51c9b4840886bc7b079f72510ee39c188f19880bf445076eb910204`.
- Application ID `com.ajadico.energy`; architectures arm64-v8a, armeabi-v7a and x86_64. Signature verification passed with the existing release certificate SHA-256 `352595663d3a78553d2259346373640396a55f3421e071f0f4ec4107bf3bfb32`.
- Web ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.4-20261026-200916.zip`, 14,332,917 bytes, SHA-256 `fbbd8ff52c28e61b57da50d57eaddd1982eeb07c2d44c00cab5b75a345d73f4d`.
- Artifact scans found the production public configuration, new connection controls, attendant supplying-tank label and corrected full-page station form. No known configured server credential, credential file or QA entrypoint was found. No physical device installation or app-store upload was performed.
- Mobile screenshots: `docs/design/2026-10-26/tank-connections/mobile-products.jpg`. Selected-station-form comparison: `docs/design/2026-10-26/station-correction/comparison-final.jpg`. Both use real widgets with local example data, not production equipment.
- Release evidence: `tmp/tank-connections-release-artifacts.json`, `tmp/tank-connections-web-final-build.log`, `tmp/tank-connections-android-final-build.log`, `tmp/tank-connections-apk-verification.json`, `tmp/tank-connections-release-database-tests.log`.
