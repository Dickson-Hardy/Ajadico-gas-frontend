# Screens, controls and backend reference

**Review snapshot:** the defects identified below have subsequently been addressed in source. See [fixes and rollout notes](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/docs/CONTROL_FIXES_2026-10-23.md) for current behavior and verification. The original mapping/findings are retained as the review record; line numbers refer to the reviewed snapshot.

Reviewed 23 October 2026 (Africa/Lagos), against the current working tree, including uncommitted changes.

This is a source-level trace of 21 screen implementations, their dialogs and shared controls. It describes implemented behavior, not proof that the installed APK or hosted backend matches these files. No production transactions were submitted. Table names below come from the active repository methods and migration chain, rather than screen titles or the original schema alone.

## How to read the backend column

- **UI**: changes the current interface or draft; no business record is written by that interaction.
- **Local**: updates application/device state. This is not server confirmation.
- **Queued**: creates a local outbox entry, then the offline service calls the named repository method when the authenticated owner can synchronize.
- **Direct**: calls Supabase immediately; inspect the result before treating the action as saved.
- **RPC**: a PostgreSQL function called through Supabase. Supabase Auth handles management email codes; an Edge Function handles tablet PIN exchange. Evidence uses Supabase Storage.
- Typing into a form normally changes its draft only. The field's backend mapping takes effect when the corresponding Save/Submit action runs.
- Repeated responsive versions of a button share one entry below. The generated companion control index lists individual source occurrences.

[Companion source index: 506 input/event declarations across 44 files](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/docs/SCREEN_CONTROL_SOURCE_INDEX_2026-10-23.md). This includes shared definitions and responsive duplicates; it is not a claim of 506 distinct visible controls.

Primary implementation layers:

- [Screen navigation and role access](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/shell/app_shell.dart:171)
- [Application state and business actions](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/state/station_app_state.dart:358)
- [Supabase repository](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/core/network/supabase_repository.dart:26)
- [Outbox action dispatch](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/core/offline/offline_sync_service.dart:369)
- [Atomic transaction RPCs](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/supabase/migrations/20261023_atomic_operations.sql:1)

## 1. Sign in

Source: [login_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/auth/login_screen.dart:104).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Station/shared-tablet mode card | Selects the station sign-in experience | Local `DeviceModePreferences`; does not grant permissions or enroll a tablet |
| Management mode card | Selects email-code sign-in | Local preferences |
| Assigned station selector | Chooses the shared tablet's branch context | Local station ID selection from the station list; backend verifies staff membership at sign-in |
| Continue/save device mode | Persists mode and station selection; clears previous identity/PIN | Local preferences; no business table write |
| Keep current mode | Leaves mode selection without changing saved mode | UI |
| Staff identifier | Accepts staff identifier/name/phone | Edge request `identifier`; server compares profile ID, display name, full name or phone |
| PIN and number keypad/delete | Enters staff PIN; keypad edits the same field | Edge request `pin`; no plaintext PIN is saved by this form |
| Show/hide credential icon | Changes field visibility | UI |
| Staff Sign in | Verifies staff, establishes Auth session and prepares/resumes shift | `signInTablet()` → Edge Function `tablet-login` → service RPC `app_verify_tablet_pin`; profile identity linking when needed; Supabase Auth session → `current_staff_profile`; attendant shift RPC `app_open_or_resume_shift` |
| Management email | Accepts invited management account address | `requestManagementCode(email)` → Supabase Auth `signInWithOtp`, with account creation disabled |
| Request/send code | Requests email OTP | Supabase Auth; no custom business record created |
| Email code | Accepts management OTP | `verifyManagementCode()` → Supabase Auth `verifyOTP` → `current_staff_profile`; active role and email verification checked |
| Verify/sign in | Opens permitted manager/director workspace | Auth session; management profile must already be authorized |
| Change email/request another code | Clears code stage, allows another request subject to cooldown | UI reset; subsequent request uses Auth |
| Change device mode + confirmation | Clears entered credentials and reopens device choice | UI/local; does not change server role |
| Authorized management unlock | Opens separate email/code management verification | See shared management unlock below |
| Need access help? / Close | Shows access instructions | UI only; does not submit an access request |

The Edge Function source exists in this checkout. Its deployment and real email/PIN round trip were not verified in this review.

## 2. Company onboarding

Source: [company_setup_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/onboarding/company_setup_screen.dart:179). Director only.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Setup step / Previous / Next | Selects one of seven setup sections | UI; moving steps does not save unsent form data |
| Refresh / Retry / Refresh status | Reloads readiness and station/policy configuration | `company_onboarding_status`, `fetchAllStations()` → `stations`, `fetchOperationsPolicy()` → `operational_policy` |
| Enter/Edit company details | Opens company editor | UI |
| Registered company name | Required company name, 2–150 characters | RPC parameter `p_name` to `configure_company_workspace` → `company_workspace` |
| Optional web URL | Optional HTTP/HTTPS company address | `p_web_url` → `company_workspace.web_url`; APK-only setup may leave it blank |
| Save company | Saves company details | Direct RPC `configure_company_workspace`; server verifies director |
| Configure/Edit approval policy | Opens policy editor | UI |
| Cashier approval limit | Non-negative maximum for cashier approvals | RPC `configure_operational_policy`, parameter `p_cashier_limit` |
| Manager approval limit | Non-negative limit, at least cashier limit | Same RPC, `p_manager_limit` |
| Expense categories | One unique category per line; 1–50 categories | Same RPC, `p_categories`; values limited to 100 characters each |
| Save company policy | Validates and saves policy with expected revision | Direct RPC `configure_operational_policy` → `operational_policy` and policy audit; rejects stale revision |
| Add station | Opens station registration | UI |
| Unique station code | Identifies branch | `registerNewStation()` → RPC `register_company_station`, station code parameter |
| Station name | Human-readable branch name | Same RPC → `stations.name` |
| Address (optional) | Branch address | Same RPC → `stations.address` |
| Register/save station | Creates branch, then reloads onboarding | Direct RPC `register_company_station` → `stations` |
| Station to configure | Selects branch for infrastructure/prices | UI selection; opening branch configuration changes context and reloads station data |
| Configure tanks, pumps & opening meters | Opens Station configuration for selected branch | Navigation; actual writes described under screen 20 |
| Configure fuel prices | Opens Fuel prices for selected branch | Navigation; screen 16 |
| Manage staff records | Opens People & access | Navigation; screen 21 |
| Station tablets section | Displays backend readiness and enrollment instructions | Read-only status; no enrollment button or enrollment implementation in this screen |
| Continue/open workspace | Leaves setup for financial overview | UI navigation; not a backend readiness override |
| Sign out | Closes the authenticated session | Supabase Auth sign-out |

**Readiness limitation:** `company_onboarding_status` currently returns `tablet_authentication_available: false` in its SQL implementation. Adding the tablet-login function files alone does not change this readiness response.

## 3. My shift

Source: [attendant_home_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/attendant/attendant_home_screen.dart:59). Attendant only.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Confirm opening reading, per pump | Confirms the displayed opening meter | `confirmOpeningReading()` changes local pump flag; persisted with later closing submission as `shift_nozzle_assignments.is_opening_confirmed` |
| Priority action card | Opens closing readings or remittance according to shift progress | Navigation only; blocked/submitted states can disable the action |
| Record closing readings | Opens Meter readings | Navigation |
| Add cash submission | Opens interim cash drop form | UI |
| Drop amount | Positive amount handed to cashier | `interim_cash_drops.amount` |
| Cash amount increment buttons | Add preset increments to the draft amount | UI; do not create separate drops |
| Notes / denomination breakdown | Optional explanation of handed-over cash | `interim_cash_drops.notes` |
| Submit Drop to Cashier | Creates pending cash drop linked to attendant and shift | `recordInterimCashDrop()` → `createInterimCashDrop()` → Direct insert `interim_cash_drops`; offline fallback queues `interimCashDrop` → `syncInterimCashDropPayload()` |
| Add POS / transfer | Opens electronic payment form | UI |
| Payment channel | Card, terminal transfer, or bank transfer | `shift_pos_transactions.payment_channel` |
| Amount paid | Positive collection amount | `shift_pos_transactions.amount` |
| POS terminal / bank account name | Identifies terminal or destination | `shift_pos_transactions.terminal_name` |
| RRN / approval reference | Stores payment reference | `shift_pos_transactions.reference_number` |
| Customer vehicle plate | Optional vehicle identifier | `shift_pos_transactions.customer_vehicle` |
| Save Transaction | Records payment; final remittance can prefill totals from these entries | `recordPosTransaction()` → `recordShiftPosTransaction()` → Direct insert `shift_pos_transactions`; offline fallback queues `posTransaction` |
| Add credit sale | Opens screen 6 | Navigation |
| Add pump expense | Opens screen 8 | Navigation |
| Fuel return / internal use | Opens screen 7 | Navigation |
| Review & submit final handover | Opens remittance when closing readings are saved, previous drops acknowledged and adjustments resolved | Navigation; actual remittance write occurs on screen 5 |
| Appearance | Switches light/dark appearance | Local |
| Sign out / End shift session confirmation | Signs out of shared device | Auth sign-out; does not itself submit or verify remittance |

Cash-drop and POS forms use direct writes when connected. Unlike several queued workflows, an online write failure returns failure; these paths queue only when repository connectivity is already marked offline.

## 4. Meter readings

Source: [closing_readings_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/attendant/closing_readings_screen.dart:119).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Opening meter, per pump | Displays existing opening value; read-only | Loaded pump/shift assignment data |
| Closing meter, per pump | Captures ending cumulative reading; validates against opening | Payload `readings[].closingReading`; mapped to `shift_nozzle_assignments.closing_reading` |
| Save dials & proceed to remittance | Saves meter values and marks local closing step complete | `recordClosingReadings()` → Queued `closingReadings` → `syncClosingReadingsPayload()`; upserts `shift_nozzle_assignments` with opening, closing, price, carried litres/value, confirmation and time; updates `nozzles.latest_meter_reading` |
| Cancel / Back | Discards only after unsaved-work check | UI |

**Navigation detail:** opening this screen from My shift uses a fullscreen dialog whose success callback closes back to My shift. Opening its sidebar view uses a callback that navigates straight to remittance. The same “proceed” label therefore has different destinations.

## 5. Shift remittance

Source: [remittance_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/attendant/remittance_screen.dart:46).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Final handover cash | Cash being handed over now; earlier acknowledged drops are added automatically | Combined value → `remittances.cash_declared`; final-hand-over split is also held in local submission state |
| POS card terminal payments | Total card collections | `remittances.pos_card_declared` |
| POS terminal transfer | Total terminal-transfer collections | `remittances.pos_transfer_declared` |
| Direct station bank transfer | Total direct-transfer collections | `remittances.bank_transfer_declared` |
| Merchant slip / transfer receipt photos | Required if any electronic channel is positive | Storage bucket `remittance-evidence`; `remittance_evidence.storage_path`, `payment_channel`, `remittance_id` |
| Submit final handover | Compares accounted value with adjusted expected sales; submits for review | `submitRemittance()` → Queued `remittanceSubmission` → `syncRemittancePayload()` → `remittances` and `remittance_evidence` |
| Cancel / Back | Checks unsaved entries before leaving | UI |

Credit totals and approved expenses/non-sale fuel are calculated from shift records, not typed here. Pending adjustments, missing closing readings or unacknowledged drops block handover. Expected sales, approved expense/non-sale snapshots and per-pump stock movements accompany the submission. Migration triggers adjust tank book stock and move the shift to `closing_pending`; cashier verification moves it to `verified`.

## 6. Credit sale

Source: [credit_sale_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/attendant/credit_sale_screen.dart:115).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Authorized customer | Selects customer account | Payload `customerId` → `credit_sales.customer_id` |
| Pump | Selects pump, its product and price | `pumpId` → `credit_sales.nozzle_id`; permanent pump UUID resolved before upload |
| Litres | Positive quantity dispensed | `credit_sales.litres`; amount calculated as litres × current pump price |
| Vehicle registration | Required vehicle plate | `vehicleReg` → `credit_sales.vehicle_number` |
| Driver name | Optional driver details | `driverName` → `credit_sales.driver_name` |
| Signed requisition photo | Requires one signed requisition image (`maxPhotos: 1`) | Storage `credit-requisitions`; RPC stores reference as `credit_sales.signed_requisition_url` |
| Record / Confirm & Record | Reviews and records sale, updating customer balance | `recordCreditSale()` → Queued `creditSale` → `syncCreditSalePayload()` → RPC `app_record_credit_sale`; inserts `credit_sales`, increments `credit_customers.outstanding_balance` atomically |
| Cancel / Back | Leaves after unsaved-work check | UI |

The RPC checks actor, station, pump/customer identity and approved credit limit, and prevents a retry from charging twice. The form can show a local save before the RPC accepts/rejects the queued transaction. The success message mentions manager review, but this RPC writes the sale and balance directly; no separate credit-sale approval action is exposed. A blank driver name is stored as `Driver` by the form.

## 7. Non-sale fuel

Source: [fuel_return_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/attendant/fuel_return_screen.dart:87).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Calibration / generator / company vehicle type | Selects purpose; generator selection attempts to choose an AGO pump | `shift_adjustments.kind`: calibration return, generator fuel or company vehicle |
| Pump | Identifies dispensing pump/tank/product | `shift_adjustments.nozzle_number`, pump UUID/name snapshot and `tank_code` |
| Litres | Positive fuel volume | `shift_adjustments.litres`; value calculated using pump price |
| Purpose / authorization reference | Required reason; vehicle use should include plate in this text | `shift_adjustments.reason`; no separate vehicle-plate input on this form |
| Evidence photos | Required proof | Storage `calibration-evidence`; references in `shift_adjustments.evidence` |
| Submit entry | Creates pending adjustment | `recordShiftAdjustment()` → Queued `shiftAdjustment` → RPC `submit_shift_adjustment` → `shift_adjustments` |
| Cancel / Back | Unsaved-work check | UI |

Current screen uses the adjustment ledger, rather than the legacy `fuel_returns` path. Approval excludes approved non-sale value from expected cash sales. Calibration approval additionally restores returned fuel to tank book stock through `review_shift_adjustment`. Generator use is restricted to AGO by application-state validation.

## 8. Pump expense

Source: [pump_expense_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/attendant/pump_expense_screen.dart:66).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Expense category | Chooses category from operational policy | `shift_adjustments.category` |
| Amount spent | Positive cash amount paid from attendant pouch | `shift_adjustments.amount` |
| What was paid for and why | Required purpose | `shift_adjustments.reason` |
| Receipt evidence | Required receipt photo | Storage `expense-receipts`; `shift_adjustments.evidence` |
| Submit expense | Creates pending expense for supervisor review | `recordShiftAdjustment(kind: expense)` → Queued → RPC `submit_shift_adjustment` → `shift_adjustments` |
| Cancel / Back | Unsaved-work check | UI |

No category configuration means submission is disabled. This expense is part of the attendant shift reconciliation; branch expenses use a different table.

## 9. Shift verification

Source: [verify_submission_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/cashier/verify_submission_screen.dart:538).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Status filter chips | Filters loaded submissions | UI; does not issue a new filtered backend query |
| Sort menu | Changes queue ordering | UI |
| Shift/submission selector | Chooses submission; prompts before discarding audit comment | UI; detail reads use already loaded state |
| Physical drawer cash checkbox | Reviewer confirms cash check | UI Boolean; individual checkbox state is not written to a table |
| POS card checkbox | Reviewer confirms card totals | UI Boolean |
| POS terminal transfer checkbox | Confirms terminal-transfer totals | UI Boolean |
| Direct bank transfer checkbox | Confirms direct-transfer totals | UI Boolean |
| Credit requisition checkbox | Confirms credit records | UI Boolean |
| Expand itemized drops / Accept Pending Drops priority action | Reveals drop details | UI |
| Acknowledge drop / Accept cash | Confirms physical receipt of a selected drop | `acknowledgeCashDrop()` → Direct `acknowledgeInterimCashDrop()` → `interim_cash_drops.status`, `acknowledged_by`, `acknowledged_at` |
| View evidence | Opens protected proof | Storage signed URL via `resolveEvidenceUrl()` |
| Previous/next evidence | Changes selected proof | UI |
| Audit comment / shortage reason | Reviewer notes; required when workflow needs explanation | `remittances.cashier_notes` on verify/flag |
| Add Audit Remark / Note Evidence Status | Focuses comment input | UI; does not save the note |
| Verify / Verify & Accept into Safe / confirmation | Requires five section checkboxes, then accepts the handover | `verifyShiftSubmission()` → Queued `remittanceVerification` → `syncRemittanceVerificationPayload()` updates `remittances.status='verified'`, `cashier_notes`, `verified_by`, `verified_at`; non-balanced submission also queues `attendant_salary_adjustments` |
| Flag difference | Marks unresolved discrepancy for director | `flagShiftUnresolved()` → same verification uploader with `status='flagged_unresolved'`; also creates queued `attendant_salary_adjustments` row |
| Adjustment Evidence / Approve / Reject / review notes | Empty-submission-queue view permits review of pending adjustments; selected-submission ledger is read-only | Shared adjustment ledger, with `review: true` only in queue-empty view → Direct RPC `review_shift_adjustment`; see shared controls |
| Record Safe Expense | Opens branch expense entry | Navigation |
| Theme / Back | Appearance or navigation, with audit-comment check | Local/UI |

**Confirmed code defect:** `acknowledgeCashDrop()` sets the drop to acknowledged locally and returns `true` whenever it finds the local drop, even if `acknowledgeInterimCashDrop()` returned `false`. There is no queued acknowledgement fallback. See findings below.

**Verification mismatch:** the recommendation card calls missing evidence/pending drops blockers, but the bottom Verify button calls a handler that checks only the five section checkboxes. That handler does not enforce those blockers or require a variance explanation. A blank comment becomes a default audit sentence.

## 10. Cash reconciliation

Source: [daily_cash_count_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/cashier/daily_cash_count_screen.dart:55).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Opening physical cash | Sets opening cash when permitted by the form | Local `setOpeningCash()`; saved as `daily_cash_counts.opening_cash` when count is submitted |
| Number of ₦1,000 notes | Counts denomination | `daily_cash_counts.count_1000` |
| Number of ₦500 notes | Counts denomination | `count_500` |
| Number of ₦200 notes | Counts denomination | `count_200` |
| Number of ₦100 notes | Counts denomination | `count_100` |
| Number of ₦50 notes | Counts denomination | `count_50` |
| Number of ₦20 notes | Counts denomination | `count_20` |
| Number of ₦10 notes | Counts denomination | `count_10` |
| Save cash count / confirm | Saves physical count and cash reconciliation snapshot | `saveDailyCashAudit()` → Direct `recordDailyCashAuditPayload()`; queued `dailyCashAudit` fallback on offline/failure → `daily_cash_counts`, one row per station/business date |
| Record bank deposit | Opens bank deposit wizard using counted/available cash | Navigation/dialog; see deposit workflow |
| Record expense / Disburse expense | Opens expense form | Navigation |
| Copy shift summary | Opens export dialog | UI; clipboard output, not a server report job |
| Deposit lifecycle/help control | Explains deposit status | UI |
| Back | Returns to role workspace | Navigation |

Saved fields also include cashier ID, cash receipts, physical-cash expenses, handed-over deposits, expected closing cash and physical total. Re-saving the same business day updates the existing row. Denomination inputs update local calculations before Save.

## 11. Record expense

Source: [expense_entry_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/manager/expense_entry_screen.dart:77).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Category | Selects configured expense type | `branch_expenses.category` |
| Amount | Positive expense amount | `branch_expenses.amount` |
| Sales Cash / Direct Bank Transfer | Selects payment source, affecting physical-cash reconciliation | `branch_expenses.payment_source` |
| Purchase/vendor description | Required details | `branch_expenses.description` |
| Receipt/invoice photo | Attaches purchase evidence | Storage `expense-receipts`; `branch_expenses.receipt_url` |
| Save / Submit for approval | Creates approved or pending expense depending on role, amount and operational policy | `recordExpense()` → Queued `branchExpense` → `syncBranchExpensePayload()` → upsert `branch_expenses` |
| Cancel / Back | Checks unsaved draft | UI |

Director entries are approved immediately in local business logic. Cashier/manager limits control auto-approval versus pending approval. Reviewer actions later update status, approver and notes through the same queued table path. This form does not use the schema's older `expenses` table.

## 12. Customer accounts

Source: [credit_customers_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/credit/credit_customers_screen.dart:78).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Search customer name | Filters loaded accounts | UI |
| Status filter chips | Filters accounts by status | UI |
| Add customer | Opens create form; director-only in current UI | UI |
| Registered company name | Customer name | `credit_customers.company_name` |
| Contact person | Customer contact | `credit_customers.contact_person` |
| Payment terms in days | Credit period | `credit_customers.payment_terms_days` |
| Approved credit limit | Maximum approved debt | `credit_customers.credit_limit` |
| Create/save customer | Creates zero-balance account | `createCreditCustomer()` state → Direct repository `createCreditCustomer()` insert; Queued `creditCustomerCreate` fallback → `credit_customers` |
| Repayment | Opens payment form for selected customer | UI |
| Repayment amount | Positive amount, cannot exceed outstanding debt | `credit_repayments.amount` |
| Record repayment / confirm | Decreases debt and records receipt | `recordCreditRepayment()` → Queued `creditRepayment` → RPC `app_record_credit_repayment`; inserts `credit_repayments`, decreases `credit_customers.outstanding_balance`, updates `last_payment_at` atomically |
| Cancel / Back | Dismisses form or navigates | UI |

Repayment payment method is hardcoded to `cash` by current application state. There is no bank-transfer repayment input in this dialog. Cashier/manager/director can record repayments; only director can add credit customers through the current button.

## 13. Station overview

Source: [manager_dashboard_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/manager/manager_dashboard_screen.dart:95).

| Control/input | What it does | Corresponding backend |
|---|---|---|
| Verify queue / Verify Submissions / verification action chips | Opens verification screen | Navigation |
| Cash count / Cash Count & Safe | Opens reconciliation | Navigation |
| Record Daily Dip / Tank Dip Audit / tank gauge click | Opens dip form | Navigation |
| Record Fuel Delivery / Fuel Delivery | Opens delivery form | Navigation |
| Manifold Changeover / Execute switch | Opens tank changeover workflow | Dialog; see below |
| Bank deposit | Opens deposit wizard | Dialog; see below |
| People/staff icon | Opens staff management | Navigation |
| Credit customers icon | Opens accounts | Navigation |
| Station Expenses / Record Safe Expense | Opens branch expense form | Navigation |
| Copy Shift Summary / Copy summary | Opens report preview/export | UI/clipboard |
| View Receipt Proof | Opens branch expense receipt | Storage signed URL |
| Approve expense / confirmation | Approves if within role/policy authority | `approveExpense()` → Queued `branchExpense` → `branch_expenses` status, approver, timestamp, notes |
| Reject expense | Opens required-reason form | UI |
| Rejection reason / Reject confirmation | Records reason and rejects pending expense | `rejectExpense()` → Queued → `branch_expenses` status and approver notes |
| Adjustment Approve / Reject / notes / Evidence | Reviews shift adjustment ledger | Direct `review_shift_adjustment` RPC |
| Theme | Changes appearance | Local |
| Logout / Stay Signed In / confirmation | Keeps or closes session | UI or Supabase Auth sign-out |

Dashboard metrics/charts/tank values are read-only summaries from loaded state. They do not represent additional write endpoints.

## 14. Tank readings

Source: [tank_dip_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/manager/tank_dip_screen.dart:176).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Physical volume per tank, litres | Records actual measured tank contents | Payload `physical_dip_litres` → `tank_dips.physical_dip_litres`; updates `tanks.current_dip_litres` |
| Dip-stick height per tank, cm | Optional raw rod measurement | `tank_dips.dip_stick_cm` |
| Save & Submit Dip Audit | Validates measurements, saves one observation per tank | `recordTankDipAudit()` → Queued `tankDipAudit` → RPC `app_record_tank_dip`; inserts `tank_dips`, updates physical dip atomically |
| Cancel / Back | Checks unsaved changes | UI |

Calculated stock and variance are derived/displayed. A physical observation does not overwrite book stock. This is not an automatic cm-to-litres calibration chart converter.

## 15. Receive delivery

Source: [fuel_delivery_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/manager/fuel_delivery_screen.dart:133).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Supplier company | Identifies fuel supplier | `tank_deliveries.supplier` |
| Receiving tank | Selects tank/product | `tank_deliveries.tank_code`, station ID |
| Waybill reference | Delivery paperwork number | `tank_deliveries.waybill_number` |
| Stated litres | Supplier's declared delivered volume | `tank_deliveries.stated_litres` |
| Purchase price per litre | Cost of incoming product | `tank_deliveries.purchase_price` |
| Physical dip before discharge | Starting measured volume | `tank_deliveries.dip_before` |
| Physical dip after discharge | Ending measured volume; must exceed before value | `tank_deliveries.dip_after` |
| Waybill/calibration chart photos | Required delivery evidence | Storage `delivery-waybills`; references in `tank_deliveries.waybill_references` |
| Step tabs / Continue / Back | Validates steps before progressing; can return to previous step | UI; no delivery recorded yet |
| Record/confirm delivery | Saves observation and inventory receipt | `recordFuelDelivery()` → Queued `fuelDelivery` → RPC `app_record_fuel_delivery`; inserts `tank_deliveries`, adds received litres to `tanks.calculated_stock_litres`, sets `current_dip_litres` atomically |
| Transit shortage confirmation / Go Back | Confirms shortage before final save, or returns to review | UI confirmation; final save uses same RPC |
| Cancel/close | Checks unsaved delivery | UI |

Received litres = dip after − dip before. Discrepancy = received − stated. Purchase price is not the retail price. The implemented delivery backend is `tank_deliveries`, not the original schema's `fuel_deliveries` table.

## 16. Fuel prices

Source: [price_change_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/admin/price_change_screen.dart:121). Director only.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| PMS / AGO product selector | Chooses product and affected pumps | `fuel_prices.product` |
| New retail price | Positive price per litre | `fuel_prices.new_price` |
| Reason/authorization reference | Required custom directive | `fuel_prices.reason` |
| Transition meter per affected pump | Sets cutoff between old/new prices | `fuel_prices.meter_snapshots`; local pump `applyPriceCutoff()` carries old-price sales forward |
| Apply price / Apply New Price confirmation | Applies local cutoff and queues station directive | `authorizePriceChange()` → Queued `priceChange` → `syncPriceChangePayload()` → `fuel_prices` upsert; stores station, time and snapshots |
| Cancel / Back | Unsaved-work check | UI |

The immediate success message verifies local state only. It is not proof of remote acceptance. The submit handler falls back to the pump's opening reading when a cutoff cannot be parsed; state validation catches decreasing cutoffs, but an invalid/empty cutoff can therefore be replaced silently when the opening reading is otherwise admissible.

## 17. Payroll & differences

Source: [attendant_salary_ledger_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/admin/attendant_salary_ledger_screen.dart:74). Director only.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Differences / Payroll tabs | Changes view | UI |
| Station filter | Filters loaded difference rows | UI |
| Difference status filter | Filters pending/approved/waived etc. | UI |
| Approve Salary Deduction / confirmation | Approves selected shortage for deduction | `approveSalaryDeduction()` → Queued `shortageAdjustment` → `attendant_salary_adjustments.status` |
| Waive discrepancy / confirmation | Waives selected difference | `waiveShortage()` → same table path, status update |
| Month selector | Chooses payroll period | UI; selected period is sent on settlement |
| Copy Payslips | Copies generated payslip text | Clipboard only |
| Export Excel (CSV) | Copies CSV text for spreadsheet import | Clipboard only; does not create/download an `.xlsx` file |
| Execute Monthly Settlement / confirmation | Calculates wages less identified deductions and records settlements | `processAllAttendantsPayroll()` / `processMonthlyPayrollSettlement()` → Queued `salaryAdjustment` → RPC `app_settle_payroll`; inserts `attendant_shortages`, marks selected `attendant_salary_adjustments` settled |
| Back | Returns to workspace | UI |

Base wage comes from `profiles.base_salary`; this screen does not edit it. The settlement RPC validates attendant, station and deduction period and protects duplicate settlement. Recording settlement does not send a bank salary payment. The current reader/writer uses `attendant_shortages` for settlement history, despite the separate `monthly_payroll_settlements` table in the original schema.

## 18. Deposit approvals

Source: [bank_deposit_verification_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/admin/bank_deposit_verification_screen.dart:46). Director only.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Refresh records | Reloads station dataset | `syncWithSupabase()` → reads including `bank_deposits` |
| Search bank/teller/bearer | Filters loaded deposits | UI |
| Awaiting/confirmed/flagged filters | Filters deposit list | UI |
| View teller slip | Opens deposit evidence | Storage `bank-teller-slips`, signed URL |
| Confirm / bank-credit confirmation | Records director's manual confirmation | `confirmBankDeposit()` → Direct repository update `bank_deposits.status='confirmed'`, `is_confirmed`, `confirmed_by`, `confirmed_at`, `director_notes` |
| Flag | Opens discrepancy reason dialog | UI |
| Discrepancy explanation | Required reason | `bank_deposits.director_notes` |
| Submit flag | Records discrepancy | `flagBankDepositDiscrepancy()` → Direct update `bank_deposits.status='discrepancy'` and reviewer/time/notes |
| Cancel / Back | Dismisses confirmation or returns | UI |

Flagged deposits cannot be confirmed through the current state method. The current screen offers no resolve/unflag action. No bank API checks an alert automatically; the director manually confirms it.

## 19. Financial overview

Source: [company_reports_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/admin/company_reports_screen.dart:326). Director only.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Refresh records | Reloads station data | `syncWithSupabase()` reads station-scoped business records |
| Financials / Fuel stock | Switches report view | UI |
| Reporting period / date range picker | Filters loaded records by dates | UI; does not fetch complete history for that date range |
| Clear dates | Removes local date filter | UI |
| Record expense | Opens screen 11 | Navigation |
| View expense receipt | Opens evidence | Storage signed URL |
| Approve expense / confirmation | Approves pending expense | Queued `branchExpense` → `branch_expenses` |
| Reject expense / rejection reason | Rejects pending expense with required reason | Same queue/table; reason in approver notes |
| Pump-adjustment evidence / Approve / Reject / notes | Reviews ledger entries | Direct RPC `review_shift_adjustment` |
| Changeover | Opens tank switch dialog | See below |
| Configure station / Station configuration | Opens infrastructure setup | Navigation |
| People & access | Opens staff management | Navigation |

The current report is based on the selected station and loaded record window. It is not a complete company-wide financial statement. Gross profit and profit after expenses explicitly show **Unavailable** because cost/remaining stock accounting is not complete. Verified sales and recorded expenses are not bank balances.

## 20. Station configuration

Source: [station_setup_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/admin/station_setup_screen.dart:81). Director only.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Add Tank | Opens storage-tank form | UI |
| Tank code | Branch tank identifier | `tanks.code` |
| Product | PMS/AGO choice | Resolves `fuel_products.code` → `tanks.product_id` |
| Capacity litres | Positive maximum tank capacity | `tanks.capacity_litres` |
| Initial stock litres | Opening stock, from zero up to capacity | Sets both `tanks.current_dip_litres` and `calculated_stock_litres` |
| Create/save tank | Creates storage tank | `createTank()` → Direct insert `tanks`; Queued `tankCreate` fallback → `syncTankCreatePayload()` |
| Station has interlocked tanks switch | Configures station manifold capability | `updateStationInterlockConfig()` → Direct `updateStationInterlockStatus()` → `stations.has_interlocked_tanks` |
| Mark as Manifold Interlocked Twin, per tank | Marks tank as eligible twin | `updateTankInterlockConfig()` → Direct `updateTankInterlock()` → `tanks.is_interlocked` |
| Add Pump | Opens named-pump editor | UI |
| Pump name | Required unique branch display name, max 80 characters | `register_named_pump` → `nozzles.display_name` |
| Fuel product | Selects fuel type | RPC product code resolves product ID |
| Supplying tank | Selects same-product tank | RPC → `nozzles.supplying_tank_id` |
| Actual opening meter | Required non-negative cumulative reading | RPC → `nozzles.latest_meter_reading` |
| Create/save pump | Creates named pump/nozzle with server-assigned identity | `createNozzle()` → Direct RPC `register_named_pump`; Queued `nozzleCreate` fallback invokes same RPC |
| Edit pump pencil | Opens rename editor | UI |
| Rename pump / Save | Changes display name, preserves permanent identity | `renamePump()` → Direct RPC `rename_named_pump`; database name-audit trigger |
| Supplying-tank dropdown on existing pump | Re-pipes pump after confirmation | `assignNozzleSupplyingTank()` → Direct `updateNozzleSupplyingTank()` → `nozzles.supplying_tank_id` |
| Execute Manifold Switch | Opens tank changeover dialog | See workflow below |
| Authorize Price Change | Opens price screen | Navigation |
| Cancel / Back | Closes editor or returns | UI; pump editor checks unsaved draft |

Interlock switches are equipment configuration flags; there is no hardware-control integration here. They do not physically open/close a valve or stop a pump.

## 21. People & access

Source: [staff_management_screen.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/admin/staff_management_screen.dart:974). Manager/director screen; action permissions differ.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Search name/phone/guarantor | Filters loaded profiles | UI |
| Clear search / reset filters | Clears local search/filter state | UI |
| Role filter | Filters list | UI |
| Station filter | Filters list within available scope | UI |
| Staff row / Details action | Opens profile information | UI; does not edit profile |
| Add staff member | Opens onboarding form | UI |
| Full legal name | Required legal identity | `profiles.full_name` |
| Display name | Friendly staff name; legal-name entry can prefill it | `profiles.display_name` |
| Assigned role | Selects role; director option shown only to directors | `profiles.role`; backend policies also govern creation |
| Assigned station | Selects branch assignment | `profiles.station_id` |
| Staff phone | Required contact | `profiles.phone` |
| Staff residential address | Required address | `profiles.address` |
| Shortee/guarantor name | Guarantor identity | `profiles.surety_name` |
| Shortee/guarantor phone | Guarantor contact | `profiles.surety_phone` |
| Shortee/guarantor address | Guarantor address | `profiles.surety_address` |
| 4-digit tablet PIN | Initial tablet credential | SHA-256 digest stored in `profiles.pin_hash`; management uses email Auth rather than this PIN |
| PIN show/hide | Changes visibility | UI |
| Monthly base salary | Director-only wage input; manager-created profiles start at zero | `profiles.base_salary` |
| Register/onboard staff | Creates profile, does not itself invite a management Auth account | `onboardStaff()` → Direct `createStaffProfile()` → `profiles`; Queued `staffCreate` fallback → `syncStaffCreatePayload()` |
| Edit salary | Opens director-only salary dialog | UI |
| New monthly salary / Save | Updates wage | `updateStaffSalary()` → Direct update `profiles.base_salary` |
| Reset PIN | Opens director-only PIN dialog | UI |
| New 4-digit PIN / Reset | Replaces digest | `resetStaffPin()` → Direct update `profiles.pin_hash` |
| Deactivate / Reactivate / confirmation | Changes access flag | `toggleStaffStatus()` → Direct update `profiles.is_active` |
| Cancel / Back / Keep editing / Discard | Closes editor/navigation with draft handling | UI |

This screen does not provide a general edit form for an existing staff member's name, address, role or station. Existing-profile write actions exposed here are salary, PIN and active status. Creating a profile does not automatically create an invited email-authenticated manager/director. Tablet identities can be linked by the trusted sign-in service when configured.

## Additional workflow: bank deposit wizard

Source: [bank_deposit_dialog.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/cashier/bank_deposit_dialog.dart:204). Opened from reconciliation or manager dashboard.

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Deposit amount | Positive amount to bank | `bank_deposits.amount` |
| All Safe Cash | Prefills draft from available cash | UI |
| Repeat last amount | Prefills last amount when available | UI |
| Bank and destination account | Free-text destination | `bank_deposits.bank_name`; no validated separate bank-account object |
| Bearer | Selects person physically taking money | `bank_deposits.bearer_name` |
| Stamped teller / NIBSS reference | Required deposit reference | `bank_deposits.teller_number` |
| Stamped teller photo | Required single photo (`maxPhotos: 1`) | Storage `bank-teller-slips`; reference saved as `bank_deposits.slip_url` |
| Notes | Optional bag seal/purpose explanation | `bank_deposits.notes` |
| Step indicator / Continue / Back | Moves between preparation, handover and review | UI validation; no deposit yet |
| Lifecycle help icon | Shows explanation of cash custody/status | UI |
| Record/submit handover | Records awaiting-confirmation deposit | `recordBankDeposit()` → Direct insert `bank_deposits`; offline record queued as `bankDepositRecord` |
| Deposit Exceeds Safe Cash / Proceed Anyway | Allows a deposit above the computed safe cash after confirmation | UI confirmation; no strict balance ceiling enforced here |
| Review Amount | Returns to draft | UI |
| Close / Cancel | Unsaved-work confirmation | UI |

This records a physical/custody event; it does not initiate a bank transfer. The teller picker is limited to one image, matching the single `slip_url` field.

## Additional workflow: tank/manifold changeover

Source: [tank_changeover_dialog.dart](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/manager/tank_changeover_dialog.dart:145).

| Input/control | What it does | Corresponding backend |
|---|---|---|
| Product selection | Selects PMS/AGO twin-tank pair | UI; `tank_changeovers.product_code` on save |
| Active/standby tank display | Pair selected from eligible interlocked tanks | Read-only selection in current dialog; not free-text tank IDs |
| Transition meter per affected pump | Captures switch cutoff; cannot be below opening | `tank_changeovers.switch_readings`; also `nozzles.latest_meter_reading` |
| From-tank closing dip | Required numeric physical observation | `tank_changeovers.from_tank_dip_litres` |
| To-tank opening dip | Required numeric observation | `tank_changeovers.to_tank_dip_litres` |
| Suggested reason chips | Append/prefill operational reason | UI |
| Reason/notes | Explanation of switch | `tank_changeovers.notes` |
| Authorize/execute switch / confirmation | Records audit and changes pump supply | `executeTankChangeover()` → Direct `recordTankChangeover()`; inserts `tank_changeovers`, then updates each `nozzles.supplying_tank_id` and `latest_meter_reading` |
| Review Again / Close | Returns to draft or closes | UI |

This path is a series of separate requests, unlike the atomic delivery/dip RPCs. Failure after audit insertion or part-way through nozzle updates can leave partial server state. Dip values are saved in the audit record and mirrored locally; this method does not update `tanks.current_dip_litres` on the server.

## Shared controls and backend behavior

| Control/input | What it does | Corresponding backend |
|---|---|---|
| Sidebar/drawer navigation | Opens permitted screen | UI role gating; does not itself write data |
| Open/close navigation drawer | Shows/hides navigation | UI |
| Director station selector | Changes branch, reloads station data | `switchStation()` → request station headers + `syncWithSupabase()` reads; no staff reassignment |
| Theme/appearance | Changes light/dark mode | Local preferences/state |
| Sign out | Clears local session workspace and closes authenticated session | Supabase Auth `signOut()` |
| Unsaved dialog: Keep editing / Cancel | Stays in current editor | UI |
| Unsaved dialog: Discard / Continue | Leaves unsent draft | UI; does not undo already saved records/uploads |
| Queue Retry / Sync now | Replays failed/pending outbox items when allowed | `retryFailedItems()` / `processQueue()` → action dispatcher → corresponding repository methods |
| Status badge | Explains local/upload/review status where interactive | UI; a local save badge is not server acknowledgement |
| Notification bell | Opens role-filtered feed | Loaded `app_notifications` plus local notifications |
| Notification item | Marks read locally and opens associated route when available | `markAsRead()` local only; no backend update |
| Mark all read | Clears unread flags locally | Local only; flags can be lost on feed reload |
| Dismiss heads-up | Hides current banner | UI only |
| Evidence camera/add tile | Captures camera image, compresses it, uploads or queues upload | `CameraCompressionService.uploadEvidence()` → Storage upload or queued `evidencePhotoUpload`; branch/actor-scoped object path |
| Remove evidence X | Removes photo from form's selected list | UI only; does not delete an already uploaded object or necessarily remove a queued upload |
| View evidence/receipt/teller/requisition | Resolves protected image and opens preview | `resolveEvidenceUrl()` → Storage signed URL |
| Adjustment Approve / Reject | Opens decision form | UI |
| Adjustment review notes | Mandatory decision explanation | RPC `review_shift_adjustment`, parameter `p_notes` |
| Confirm adjustment decision | Saves approved/rejected entry under authorized limit; no self-review | Direct RPC `review_shift_adjustment` → ledger; calibration approval updates tank book stock atomically |
| Copy Formatted Text | Copies report text | Clipboard; no backend |
| Copy Excel / CSV Data | Copies report CSV | Clipboard; no backend/download |
| Close report | Closes preview | UI |
| Inactivity warning: stay active | Resets inactivity timer | Local security manager |
| Management unlock email/code | Verifies authorized management in a separate session | Supabase Auth OTP + `current_staff_profile`; ends verifier session then clears local lockout for correct station |
| Management unlock request/verify/change-email/cancel | Requests OTP, checks code, resets form or closes | Auth calls for request/verify; UI for reset/cancel; does not change staff role or repair server-side PIN attempts |

Server business access is controlled by the authenticated staff identity and branch-scoped RLS/migration guards, in addition to UI role checks. Selecting a branch header cannot legitimately authorize cross-branch staff access.

## Findings and implementation gaps

1. **Cash acknowledgement can report success after backend failure.** `acknowledgeCashDrop()` does not gate its local acknowledged update on `ok`, and returns true for a local record even when the direct repository call fails. This can affect safe totals and unblock attendant handover on one device while other devices still see a pending drop. [State](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/state/station_app_state.dart:3412), [repository failure result](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/core/network/supabase_repository.dart:1080).
2. **Tank changeover can partially commit.** Audit insertion and per-pump routing updates are separate requests. Its dips are not written back to the server tank measurements. [Repository](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/core/network/supabase_repository.dart:1607).
3. **Interlock switches change locally before remote success.** Station and tank flags are assigned before awaiting repository updates; failure returns false without restoring previous flags. [State](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/state/station_app_state.dart:3059).
4. **Invalid price cutoff can become an opening reading.** Parsing falls back to `n.openingReading`; an apparently entered cutoff can therefore be replaced rather than rejected if the resulting fallback passes state validation. [Price handler](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/admin/price_change_screen.dart:238).
5. **Verification blockers are not enforced by the final button.** Missing evidence and pending cash drops are presented as blockers, but `_verify()` checks only section checkboxes and `_performVerify()` supplies a default note when blank. State/repository verification also does not implement these particular review gates. [Recommendation cards](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/cashier/verify_submission_screen.dart:211), [handler](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/cashier/verify_submission_screen.dart:606), [button](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/features/cashier/verify_submission_screen.dart:1107).
6. **Readiness still reports tablet authentication unavailable.** SQL returns false, while the checkout now contains tablet-login code. Hosted readiness/deployment must be checked rather than inferred from source availability. [Status SQL](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/supabase/migrations/20261015_company_onboarding.sql:171).
7. **Some controls intentionally have no backend persistence.** Audit checkboxes and notification read flags are local. CSV/print-labelled actions copy text; bank confirmation is manual; hardware flags do not operate equipment; payroll settlement does not send salary payments.
8. **Financial reporting is incomplete by design.** Loaded selected-station records are filtered locally; profit is unavailable. The title should not be read as a complete historical, all-company P&L.
9. **Closing-screen success navigation differs by entry point.** From My shift it closes the dialog; from its sidebar view it advances to remittance, despite the same button wording.
10. **Removing evidence does not undo upload.** Removing an image clears the form selection but does not delete a previously uploaded object or necessarily cancel its upload queue entry. Abandoned/replaced photos need a storage lifecycle policy if cleanup is expected. [Photo removal](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/core/widgets/evidence_photo_picker.dart:115).
11. **Two cash tests depend on a fixed past date.** The tests construct receipts/drops/deposits on 21 October 2026 without setting `setCashBusinessDateForTesting`, whereas reconciliation getters filter by today's business date. On this run, expected receipts/deposits became zero. This is a reproducible fixture/date mismatch; it is not evidence by itself of a production cash-calculation defect. [Fixtures](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/test/safe_cash_reconciliation_test.dart:27), [date filter](C:/Users/NEWUSER/Documents/antigravity/intelligent-bose/lib/state/station_app_state.dart:910).

## Validation

- Source tracing covered screen callbacks, shared form widgets, state handlers, offline action dispatch, repository methods, Edge Function code and SQL migrations.
- Local isolated database harness: **24 scenarios passed**, including onboarding writes/reloads, policy revision conflicts, branch/role authorization, credit and repayment atomicity, delivery/dip behavior, shift resume, payroll, cash-drop/POS ownership, and rollback/retry behavior.
- Tablet-login handler: **5 tests passed** using injected service dependencies.
- Flutter suite: **45 passed, 2 failed**. Both failures are in `safe_cash_reconciliation_test.dart`: “safe-cash equation excludes drops that a verified shift already declares” and “printed safe-cash equation equals the computed expected closing cash”. The fixed-date mismatch is explained above.
- These tests do not establish hosted deployment, real OTP delivery, real Storage/camera behavior, every rendered button interaction, or two-device consistency. The code findings above were not fixed in this review.
