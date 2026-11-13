# Staff workspaces and company overview — 28 October 2026

Release 1.0.9+10.

## Behavior

- Director sign-in opens All stations. Setup and opening values remain available as a separate destination; leaving setup returns to the overview.
- The overview reads every station from the backend, independent of the selected station: reported sales/cash, customer balances, measured fuel, review queue, pending deposits, and latest recorded safe count. Active shift sales may not be submitted yet; these are labelled reported totals, not audited profit.
- Attendants have My shift and My records bottom tabs. My records shows only the signed-in account: handovers, pump readings, payment breakdown, monthly base salary, shortage review and existing payroll statements. Pending shortages are explicitly separate from confirmed deductions. No payroll statement is fabricated.
- Managers/directors assign one or more active pumps to an active attendant for a station, Lagos business day and shift period, up to seven days ahead. They may change/cancel an unstarted plan. Started assignments are locked.
- Valid staff may sign in without an assignment and view their own records. Sales and cash collection require an assigned open shift. Missing daily dips remind managers but do not block assigned sales.
- A previous attendant must submit all closing readings and handover before pumps are released. Cashier verification may follow later. A pump can be reassigned during the same day/period after release. Assignment history is retained.
- Closing readings and meter roll-forward are transactional. An identical retry after handover does not rewind a later shift's meter. Opening readings and prices are captured by the server at shift start.
- Directors can correct an unused starting meter from its existing pump editor, with a reason and audit record. Pumps with trading history cannot have their starting meters rewritten.

## Backend

Migration: `20261028153446_station_overview_staff_records_and_pump_assignment.sql`.
SHA256: `e2c6ef1a2a0b18af60b896c3e391b032277f3135b0b1c871a432f59568abfb6a`.
Deployed through Supabase MCP and recorded atomically in `deployment_history.migrations`. All 20 migration filenames/hashes match the canonical ledger. No production fixture data was created.

New assignment table uses RLS, signed-in read restrictions, and no direct client writes. Assignment, own records, company overview and closing RPCs reject anonymous callers and derive/check the actor at the backend. Existing live shifts retain only their actual pump rows; empty legacy login sessions become unstarted plans. Preflight found no conflicting open pump owners.

## Validation

- 92 Flutter tests passed, including responsive navigation, a second staff tab, multi-pump selection, and starting-meter correction.
- 36 existing database regressions and 9 new workspace database scenarios passed in isolated PGlite.
- Flutter analyzer: no issues.
- Browser plugin unavailable; CUA browser controls/Playwright used for desktop and 320px mobile preview checks. Preview uses example data and is excluded from release.
- Production privilege readback confirms RLS, no anonymous RPC execution and no direct assignment writes. Advisor baseline remains: private PIN attempts intentionally have no client policy, pg_net location, existing public auth helper, authenticated definer RPC notices, and leaked-password protection disabled. No new unrestricted anonymous endpoint was added.

Build, artifact hashes, deployment links and live JavaScript checks are recorded in `tmp/staff-workspaces-release-manifest.json` after packaging. Android is signature-checked; no device installation is claimed.

## Published web release

Production: https://ajadico-gas.pages.dev/

Immutable deployment: https://4a7e0ba4.ajadico-gas.pages.dev/

Both serve version 1.0.9+10 and JavaScript SHA256 `23046ff722a47bff303d8ce504f69c9a96c2fb4451e2b315510a2c00f87ec5b7`.

Browser evidence: `C:/Users/NEWUSER/.codex/visualizations/2026/10/28/staff-workspaces/` (example data, no production seed).

Existing advisor guidance: https://supabase.com/docs/guides/database/database-linter and https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection

## New and changed screen controls

| Screen | Control | Result and backend |
|---|---|---|
| All stations | Refresh | Reloads director-only `app_company_station_overview` across all stations |
| All stations | Setup and opening values / People and access | Opens existing setup or staff administration |
| All stations | View station reports | Selects that station and opens existing reports; waits if data is syncing |
| My records | Sales history / Pay and shortages | Changes the local section; reads only the signed-in person's `app_my_staff_records` result |
| My records | Sales row | Expands pump readings and payment breakdown |
| My records | Refresh / Load earlier shifts | Reloads own records or requests the next 50 handovers using timestamp and ID cursor |
| My shift | Check assignment and start shift | Calls `app_open_or_resume_shift`; today's assigned period starts, otherwise shows the waiting reason |
| Assign shift pumps | Date / shift / attendant | Loads `app_shift_assignment_options` and restores the chosen attendant's unstarted plan |
| Assign shift pumps | Pump checkboxes | Selects one or more available pumps; another attendant's active allocation is disabled |
| Assign shift pumps | Assign pumps | Calls `app_assign_shift_pumps`; validates station, role, timing and conflicts, and audits the assignment |
| Assign shift pumps | Remove planned assignment | Confirms then calls `app_cancel_shift_assignment`; only unstarted plans can be removed |
| Existing pump editor | Name / starting meter / reason | Director correction calls `app_edit_starting_meter`; unused meters only, reason audited |
| Closing readings | Save and continue | Syncs through `app_save_assigned_closing_readings`, atomically saving assigned pumps and advancing meters |

## Download artifacts

- APK: `C:/Users/NEWUSER/Downloads/Ajadico-release-live-backend-20261028-181242.apk`
- Android package `com.ajadico.energy`, versionName 1.0.9, versionCode 10; 66,458,915 bytes.
- APK SHA256: `512a0646aaacdcdaabfa0f29bdce5fdfb27011ddb56dc190cf4cb0caf972cf69`.
- Signing certificate SHA256: `352595663d3a78553d2259346373640396a55f3421e071f0f4ec4107bf3bfb32` (matches previous release).
- Web ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.9-20261028-180102.zip`
- ZIP SHA256: `e0c403022e1f41c0b51a98ce318060135f3ccc90f4ec6ed9eae40a8dd9747f8d`.
- Both bundles contain the new feature markers and the correct public backend configuration; known server credentials and QA entrypoints are absent.
