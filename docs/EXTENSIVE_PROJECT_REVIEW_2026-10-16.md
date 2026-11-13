# AJADICO — extensive implementation review

Review date: 16 October 2026, Africa/Lagos.

## Decision

The application has substantial operational workflows, not just demonstration screens. It is **not ready for unrestricted live station operations**. Financial correctness, branch isolation, session recovery, staff authentication and production deployment alignment remain release blockers.

This is an implementation review, not an exhaustive security assessment or visual audit. Findings below come from current source, executed tests, existing deployment records and a fresh read-only production OpenAPI schema inventory. No financial transactions, production writes, email sends, migrations or app fixes were performed for this review. A report file was added.

Files were being changed by another work stream during the review. One full test run encountered a temporary manager-dashboard compilation failure; the saved file subsequently contained a valid build method and a later analyzer run reported warnings only. Test results describe their individual runs, not an immutable release commit. Freeze a candidate revision before acceptance testing.

## What is genuinely implemented

| Workflow | Existing implementation | Qualification |
| --- | --- | --- |
| Management authentication | Existing-account email OTP; email-confirmed Auth identity mapped to an active manager/director profile | Real email delivery and successful APK sign-in still require user acceptance. Provisioning records do not establish completed verification. |
| Company onboarding | Director-only company details, policy setup, branches, equipment, staff, tablet availability and readiness review | Tablet authentication explicitly remains unavailable; saved configuration does not authorize go-live. |
| Branch registration | Protected RPC and stable station UUID/code | Several older operational reads/writes do not consistently use that boundary. |
| Named pumps | Permanent UUID, station-scoped backend create/rename, editable arbitrary names, validation and history migration | Internal numeric keys remain in older meter forms; user-facing nozzle terminology is not fully removed. |
| Tank configuration | Capacity/product, physical and book values, supplying tank/interlock setup and tank gauge | Physical measurement and accounting changes are not consistently isolated in persistence. |
| Attendant ledger | One-shift overview, readings, interim drops, electronic collections, credit, pump expenses/non-sale fuel, final cash handover | Restart recovery and some reconciliation dependencies remain incomplete. |
| Shift adjustments | Server-side submission/review, configured policy, evidence references, approved-only totals and remittance snapshot checks | Requires a real authenticated staff session; that login service is missing. |
| Cashier workspace | Queue filters, variance summary, evidence, acknowledgement, verification, flagged differences and safe count | Confirmed accounting and acknowledgement defects below. |
| Manager operations | Exception-first dashboard, delivery wizard, dip comparison, manifold changeover, expense review | Better workflows do not make the underlying multi-write operations atomic. |
| Banking | Teller evidence, bearer/destination, preparation/review and director confirmation/dispute | The displayed lifecycle is richer than the persisted draft/dispatch state model. |
| Credit ledger | Customer balances, dispensing records and repayment entry UI | Balance mutations and repayment history are not yet accounting-safe. |
| Payroll | Director review, configured salary, shortage/excess calculations and settlement history | Identity, period, restart and duplicate-settlement issues remain. |
| Reports | Date filters, loaded-record summaries, stock overview, CSV/text copying | Not complete company accounts; no native PDF/printing pipeline. |
| Offline queue | Persisted outbox, UUIDs on several transactions, owner/station binding and frozen-session replay | Not all dispatchers are idempotent; connectivity and recovery have gaps. |
| Build tooling | Public configuration whitelist, rejection of server keys and missing release signing, local APK helper | Latest recorded artifact is debug-signed and predates current edits. |

## Findings

P1 means resolve before using the affected workflow with real money, fuel or access. P2 means a significant usability, evidence or release-quality defect. These priorities are operational triage, not claims of an independently validated exploit.

### F01 — P1: verified shift cash can be counted twice

`totalUnverifiedInterimDrops` builds its verified set from **submission IDs**, then compares those values to **shift IDs**. The app generates different UUIDs for the submission and shift. Consequently, acknowledged drops can remain included as unverified cash even after the full cash declaration has been counted as verified receipts.

For the notebook-style example: acknowledged submissions of ₦1,190,000 plus a final ₦10,000 make ₦1,200,000. After verification, the current formula can show ₦2,390,000 rather than ₦1,200,000 before expenses/deposits, because it adds the earlier ₦1,190,000 again.

Evidence: `lib/state/station_app_state.dart:2160`, `:2172`, `:1144`.

Required correction: reconcile by stable shift identity and explicit cash custody, with tests for pre-verification, post-verification, restart and repeated sync.

### F02 — P1: cash-drop acknowledgement reports success after backend failure

The repository returns false when disconnected or when the update fails. State nevertheless changes a matching local drop to acknowledged and returns true. The cashier then sees a successful cash acceptance. There is no acknowledgement outbox action in this path to make the failed write durable later.

Evidence: `lib/core/network/supabase_repository.dart:754`; `lib/state/station_app_state.dart:2743`.

Required correction: either await a confirmed server transition or durably queue a distinct pending acknowledgement; do not present it as remotely accepted. Verify the affected row, not merely a successful HTTP update with potentially zero rows.

### F03 — P1: tank writes can affect another station and overwrite newer accounting

`syncTankStockPayload` and the mirror update in `syncTankDipPayload` filter by tank code only. A code such as T1 is not a global tank identity. The delivery/dip paths also queue absolute book-stock values, which can overwrite a more recent sale or calibration delta from another device.

A physical dip audit should record an observation. Its dispatcher currently also writes the old book-stock snapshot back into the tank read model.

Evidence: `lib/core/network/supabase_repository.dart:1543`, `:1844`; `lib/state/station_app_state.dart:1085`, `:1665`, `:1736`.

Required correction: immutable tank UUID plus station validation, transactional inventory movements, and measurement-only physical audits. Test two branches both containing T1 and two concurrent devices.

### F04 — P1: live delivery schema does not accept the current payload

A fresh read-only OpenAPI inventory of gasstation production showed that `tank_deliveries` lacks **station_id** and **waybill_references**. Both are sent by `recordFuelDelivery`, and the dispatcher inserts the payload unchanged. The prerequisite SQL exists locally but its columns were absent from the exposed production schema at review time.

Stock is queued separately before the delivery record, so a tank balance may update while the corresponding delivery audit remains failed.

Evidence: `supabase/migrations/20261013_delivery_evidence.sql`; `lib/state/station_app_state.dart:1665`; `lib/core/network/supabase_repository.dart:1565`; production metadata inventory, 16 October.

Required correction: review/deploy the targeted prerequisite with approval, then make stock plus delivery/evidence recording one atomic operation. Do not reapply the broad legacy bootstrap as a shortcut.

### F05 — P1: price-change persistence and live meter accounting do not match

The queued directive has no station ID. The checked-in price directive trigger fills product, price and effective timestamp but does not supply the station. The read path filters fuel prices by station UUID, so an unscoped directive is not a reliable station price update.

Locally, `authorizePriceChange` updates `_pmsPrice`/`_agoPrice`, resets opening readings and clears closings, but does not replace each pump's immutable `pricePerLitre`. The app also lacks a durable split of pre-change and post-change metered revenue in this flow. A locally changed headline price is not proof the next sales calculation is correct.

Evidence: `lib/state/station_app_state.dart:1792`; `lib/models/nozzle.dart:1`; `lib/core/network/supabase_repository.dart:1061`, `:1581`; `supabase/backend_bootstrap.sql`, `app_price_directive_fill`.

Required correction: station-scoped transactional authorization, immutable tariff segments/cutoff readings, correct pump prices and two-device acceptance. Live installed trigger definitions were not inspected, so no assertion is made that they exactly match repository SQL.

### F06 — P1: the operational shift cannot reliably resume after logout/restart

The current shift ID and closing/remittance flags are in memory. Changing user or clearing the session resets them; a subsequent attendant login opens a new UUID. Persisting queue items does not restore the original active shift workspace, opening confirmations or collected credit records. The loader does not fetch and rebuild the active shift and its pump assignments.

Evidence: `lib/state/station_app_state.dart:432`, `:449`, `:460`, `:469`, `:525`, `:762`.

Required correction: explicit server-owned shift start/resume/close, local recovery keyed by the same identity and safe handover when a tablet/user changes. Shift classification should be configured business time, not an assumed device-hour cutoff.

### F07 — P1: refresh can erase local meter progress and retain stale remote decisions

The loader replaces pump objects with latest meter values, unset closings and unconfirmed openings. It does not merge in-progress readings. For existing remittances it does the opposite: matching IDs are skipped, so another device's later verification or flag can remain stale locally. Locally created credit-sale records are not rebuilt from remote sales.

Evidence: `lib/state/station_app_state.dart:833`, `:948`, `:640`, `:1381`.

Required correction: merge by identity/version, preserve active drafts, refresh authoritative review status and restore all current-shift entries. Do not choose a first available station silently when an assigned station disappears.

### F08 — P1: offline support is inconsistent under an actual network outage

Repository `isConnected` is set when Supabase initializes, not by ongoing network reachability. The heartbeat reads that flag. Several operations only queue when the flag is false; if Wi-Fi/mobile data disappears after initialization, a direct insert can fail and return null without entering the outbox. Interim cash drops, deposits and POS entry use this pattern.

Other operations always enqueue, so their offline behavior differs from the direct-write forms. Queue durability also uses an unawaited SharedPreferences write; enqueue completion is not a confirmed disk commit. Base64 evidence in that preferences queue has privacy and size implications.

Evidence: `lib/core/network/supabase_repository.dart:122`, `:711`, `:790`, `:922`; `lib/state/station_app_state.dart:1978`, `:2700`; `lib/core/offline/offline_sync_service.dart:105`, `:398`.

Required correction: a durable local transaction/outbox store, consistent enqueue-first writes, explicit authentication-versus-connectivity state and airplane-mode/power-loss tests. Never label data securely stored merely because it exists in preferences or memory.

### F09 — P1: credit dispensing and customer balance can diverge

Sale insertion and customer outstanding increment are separate requests. If the sale succeeds and the balance increment fails, the error is swallowed. The queue item is treated as successful. A retry encountering an existing sale does not repair the missing balance increment. The local sales record also uses a different ID from its persisted transaction.

Evidence: `lib/core/network/supabase_repository.dart:1425`; `lib/state/station_app_state.dart:1381`.

Required correction: one transactional, idempotent sale operation with a common sale UUID and server-derived balance/ledger movement.

### F10 — P1: credit repayment has no durable transaction history or retry protection

Repayment queues only customer ID and amount, then calls a balance-delta RPC. It does not insert `credit_repayments`, capture payment method/reference/actor or pass a repayment UUID. If the server applies the delta but the response is lost, replay can subtract it again. A floor of zero does not prevent an incorrect balance reduction.

The production schema includes a repayment table with customer, amount, payment method and recorded-by fields, but this path does not use it.

Evidence: `lib/state/station_app_state.dart:1453`; `lib/core/network/supabase_repository.dart:1658`; read-only production table metadata.

Required correction: immutable repayment ID, transaction record and balance update in one server transaction, with explicit overpayment policy and custody/bank proof where applicable.

### F11 — P1: payroll settlement is not safely keyed or period-bounded

Settlement finds deductions by normalized attendant name, not UUID, station and period. It consumes all currently approved adjustments matching that name. Adjustment statuses are changed in memory, but that settlement path queues the settlement rather than persisting the consumed adjustment statuses in the same transaction. Restart can re-expose deductions for another settlement. State has no authoritative unique staff/period settlement guard.

The payroll summary similarly groups by name and aggregates adjustments without selected-month filtering; fetched settlement history is limited to 30 rows. UI checks therefore cannot be the final duplicate-payment control.

Evidence: `lib/state/station_app_state.dart:1881`, `:1949`; `lib/features/admin/attendant_salary_ledger_screen.dart:406`; `lib/core/network/supabase_repository.dart:1618`.

Required correction: staff UUID plus station/period, explicit included adjustment IDs, server uniqueness and atomic settlement/consumption. Carry-forward deficits need a durable next-period rule.

### F12 — P1: operational reads and safe totals lack consistent branch/date scope

Staff, interim drops and POS fetch methods accept a station argument but do not filter by it. Remittances are fetched without station scope and limited to 30 rows. Cash-drawer aggregates sum loaded data without a business-day boundary. New cashier drop summaries filter attendant but not shift.

Branch expenses are created with station **code**, while their loader resolves and filters by station **UUID**, despite production `branch_expenses.station_id` being text. Those locally created expenses can disappear from the reloaded view. Some loaders remove their station predicate entirely when resolution fails.

Evidence: `lib/core/network/supabase_repository.dart:397`, `:692`, `:772`, `:1273`, `:1638`; `lib/state/station_app_state.dart:1485`, `:2122`; `lib/features/cashier/verify_submission_screen.dart:170`.

Required correction: enforce station scope server-side and in queries; use one canonical station identity, explicit business day/shift and pagination. Fail closed on failed station resolution.

### F13 — P1: normal attendant/cashier login is still unavailable

The client correctly refuses to turn a successful PIN boolean into an authenticated session. It requires a real Auth session matching that active staff profile and station. The onboarding backend explicitly returns tablet authentication unavailable; no trusted enrollment/PIN-to-Auth implementation was found in the supplied functions.

Management Auth provisioning is separate and does not complete station-tablet enrollment. Account-link documents record the two director mappings; they do not prove either email has been verified or an APK login completed.

Evidence: `lib/core/network/supabase_repository.dart:319`; `supabase/migrations/20261015_company_onboarding.sql:171`; `docs/DIRECTOR_ACCOUNT_ACTIVATION_2026-10-15.md`.

Required correction: trusted, revocable per-station tablet enrollment and authenticated staff sessions, plus real attendant/cashier acceptance before a pilot.

### F14 — P1: staff onboarding/access and legacy policy safety remain unfinished

Create/reset staff paths still write the entered PIN directly into `pin_hash`. Offline staff creation returns an active-looking profile without a persistence/outbox path. Creating a management staff record does not invite or link an Auth account.

Legacy SQL contains broad anonymous/authenticated write policies and public evidence access. Older policy helpers compare `profiles.id` directly to `auth.uid()`, while newer account linking intentionally separates those IDs. The newer protected RPCs do not establish that all legacy tables/APIs have been secured.

Evidence: `lib/core/network/supabase_repository.dart:451`, `:504`, `:552`; `supabase/rls_policies.sql:30`; `supabase/backend_bootstrap.sql:513`; onboarding migration comments.

Required correction: trusted server-side staff provisioning/PIN hashing and reset, explicit account-invitation status, narrowly scoped policies, private evidence buckets and a separately verified policy rollout. **Current live RLS/grants/storage policies were not enumerated, and no exploit or production write was attempted.** Treat this as an unresolved release gate, not a claim that every legacy policy remains installed.

### F15 — P2: persistence and governance labels are not always truthful

Credit-sale and pump-expense forms have constant Saved locally badges before submission. The shared status component includes claims of secure storage and ledger locking that are not established by its inputs. Aggregate queue/network state cannot prove that a specific business record was uploaded or verified. Some pages advertise active dual custody even where the implementation is a single actor plus a confirmation dialog.

Evidence: `lib/features/attendant/credit_sale_screen.dart:398`; `lib/features/attendant/pump_expense_screen.dart:204`; `lib/core/widgets/operational_status_badge.dart`; `lib/features/admin/price_change_screen.dart:355`.

Required correction: derive per-record draft/local/queued/failed/remote/review states from real receipts and events. Distinguish confirmation from independent approval.

### F16 — P2: cashier recommendation/navigation controls are unfinished

Several recommendation actions use empty callbacks. Changing selected submissions does not reset all review checkboxes; applying a filter changes the selected index without the same comment/discard handling. Pending-drop summaries span shifts. The primary verification method checks the review checkboxes but does not independently enforce all blockers advertised in the recommendation card.

Evidence: `lib/features/cashier/verify_submission_screen.dart:122`, `:197`, `:226`, `:238`, `:250`, `:515`, `:616`.

Required correction: functional section navigation, reset per-submission review state, uniform discard guards and server-enforced transition prerequisites. Missing evidence and pending custody must not merely be warning text.

### F17 — P2: setup-driven authority is undermined by preview fallbacks

The expense preview still substitutes ₦10,000/₦50,000 if policy is absent. Actual submission requires policy, but the preview can display authority that was never configured. Unknown account-link status is marked Needs review in setup while its explanatory fallback can still say the profiles are Auth linked.

Evidence: `lib/features/manager/expense_entry_screen.dart:584`; `lib/features/onboarding/company_setup_screen.dart:347`.

Required correction: show unavailable/unknown explicitly and obtain all limits from saved setup. Distinguish profile creation, Auth linking, email verification and tablet enrollment.

### F18 — P2: reports and exports are useful summaries, not final accounts

The report now correctly warns that filters apply to loaded records and that profit is unavailable until costs/stock are reconciled. That is a useful improvement. Nevertheless, loaded-record limits, mixed scope and missing transaction history mean it cannot yet produce complete branch/company statements. Historical deliveries are not reloaded into `_deliveries` by the main state loader.

The export path copies CSV/text to the clipboard, rather than generating a file/PDF or invoking a print service. Some exported headings still use AJADICO ENERGY LIMITED rather than the configured registered company name.

Evidence: `lib/features/admin/company_reports_screen.dart`; `lib/features/reports/shift_summary_export_dialog.dart:36`; `lib/state/station_app_state.dart:762`.

Required correction: query complete period-scoped accounting data, reconcile fuel cost/closing stock, use company setup identity and implement actual document download/share/print where promised.

### F19 — P2: bank-deposit stages are primarily a guided form

The screen presents prepared, handed over, awaiting confirmation, confirmed and disputed stages. It persists the deposit after the teller/reference/evidence form is completed, not as separately recorded draft, dispatch and bank-arrival events. It can also allow an amount exceeding computed available cash after confirmation; zero available cash does not trigger that warning branch.

Evidence: `lib/features/cashier/bank_deposit_dialog.dart:213`; `lib/core/network/supabase_repository.dart:922`.

Required correction: define and persist the desired custody lifecycle, validate available funds server-side, and keep bearer, initiating cashier and confirming director as separate identities.

### F20 — P2: tests are not yet a release acceptance gate

Tests cover valuable behaviors, but failures remain and some tests encode optimistic local behavior. The cashier test explicitly expects acknowledgement success while configured offline, thereby asserting F02 rather than detecting it. Several responsive tests check widget presence rather than real server outcomes, and one temporarily replaces the error handler in a way that weakens overflow evidence.

The latest full run reproduced a real CompanyReportsScreen horizontal RenderFlex overflow of 78 pixels at 320×568 and text scale 1.3. This is rendered widget-test evidence, not a screenshot-based visual review. The director test's off-screen tap never reaches its expected confirmation dialog. The policy editor and pump editor tests fail on pending timers after widget disposal; these are test lifecycle failures, not proof their save guards are wrong.

Evidence: `test/cashier_workspace_test.dart:145`; current test runs described below.

Required correction: repair tests without weakening assertions; add failure/retry, different-shift/station, restart, price-cutoff and concurrent-device cases. A green widget test suite would still not replace a real reconciled pilot shift.

### F21 — P2: APK and readiness evidence lag behind the working tree

The project-root current test APK is dated 15 October and debug-signed. Operational/UI files were edited on 16 October. No new APK was built in this review. The 14 October readiness report predates Auth provisioning and the test APK, so its 50% evidence score should not be presented as a freshly recalculated current percentage.

Release signing is correctly guarded in Android configuration; do not bypass that guard or label a debug-signed package a production release. The project still declares version 1.0.0+1, so release versioning also needs deliberate management.

Evidence: `docs/LOCAL_APK_BUILD_2026-10-15.md`; `scripts/build_android_local.ps1`; `android/app/build.gradle`; `pubspec.yaml`; `docs/OPERATIONS_AND_READINESS_2026-10-14.md`.

## Verification performed

- Current Flutter SDK identified as 3.47.7, Dart 3.13.5. The older cached Flutter used for the previous APK is not the current package configuration's SDK.
- Initial full Flutter suite: 16 passed, 5 failed entries, including two load failures during the temporary manager-screen compile error.
- Targeted repeat after that file was saved: manager workspace passed; director workspace, approval-policy editor, pump editor and general workspace test failed. Individual failures do not by themselves establish which are stale assertions versus app defects.
- **Final full Flutter suite: 17 passed, 4 failed, exit code 1.** No manager-screen load failure in this repeat. Failing cases: director confirmation dialog not opened after off-screen tap; policy editor pending timer; pump editor pending timer; CompanyReportsScreen overflow at 320×568, text scale 1.3. This supersedes the initial full run as the latest suite result, but does not erase the fact that files changed while checks were running.
- Latest completed analyzer run at this point: no reported compilation errors; two warnings (unused shell `scheme` local and unused test import).
- Python release-configuration tests: 4 passed.
- Standalone adjustment arithmetic/serialization checks: 8 passed.
- Standalone named-pump identity/validation checks: 22 passed.
- Fresh production metadata checked table/column contracts only; no transaction/customer records or PIN hashes were needed for that inventory.
- No current-build Android installation, true network outage, process-kill recovery, independent account role exercise, real camera/storage round trip or complete money/fuel reconciliation was performed.

## Recommended completion order

1. Freeze a candidate revision; repair failing tests and establish clean analysis.
2. Correct the cash custody formula and acknowledgement transitions with regression tests.
3. Standardize station/tank/staff/shift identifiers and enforce station/business-day scope.
4. Make inventory, price segments, credit sales/repayments and payroll transactional and idempotent.
5. Align the delivery schema through the reviewed targeted migration.
6. Implement open-shift recovery and consistent durable offline writes; test loss of signal and power.
7. Finish staff/tablet authentication and verify legacy policy/storage restrictions separately.
8. Finish truthful status labels, functioning recommendation actions and period-complete reporting.
9. Complete a pilot on real devices: setup → attendant sales/credit/expenses/non-sale fuel → interim cash acknowledgement → final handover → cashier verification → safe count → banking → director review.
10. Only then build a versioned, properly signed release candidate and record its exact source revision/hash and acceptance results.

## Percentage interpretation

No new overall completion percentage is assigned in this review. Lines changed, screen presence and widget-test pass rates are not production-readiness percentages. The 14 October score is dated evidence with a specific methodology, not a current certification. The correct present decision is substantial implementation with multiple unresolved release gates.
