# Distinct roles, branch cash handovers and salary payments

Implemented locally on 3 November 2026. Not deployed to production.

## Roles

| Role | Daily responsibilities |
|---|---|
| Attendant | Assigned pumps, readings, shift accounting and cash submission to the cashier. |
| Cashier | Count and acknowledge attendant cash, reconcile branch cash, hand cash to a named admin, record admin-approved salary payments. |
| Manager | Branch operations, pump assignments, daily tank dips, product receipts and end-of-day cash handovers. An explicit cashier assignment still enables collection and reconciliation duties. |
| Admin / Director | One role with multiple named users. Company and branch oversight, approvals, product receipts, salary approval/payment, bank confirmation and documented intervention. Does not perform routine attendant cash collection or daily dip entry. |

The existing `director` role remains the canonical database and Dart value. The migration converts legacy `admin` rows to `director` and rejects new legacy-alias rows. No second admin role or duplicate account is introduced.

Admin navigation now puts company oversight and decisions/payments together. Branch daily-entry destinations are removed from admin navigation; the shell also checks access before rendering a destination reached by an existing shortcut. The all-station home surfaces branches needing follow-up and links to cash handovers and salaries. Stock/delivery workflows retain their existing quantity calculations.

Salary-difference waivers now require an admin reason and retain the previous decision in the responsibility audit. Differences already included in settled payroll cannot be silently reopened.

## Physical cash custody

`branch_cash_handovers` records the branch, business date, amount, sender and named admin recipient, with server-derived names and timestamps. Cashiers and managers can submit; only the named admin can confirm or flag the counted amount. A difference must first be flagged and subsequently resolved with a note. The declared amount remains immutable. Each review preserves its previous values and decision in the responsibility audit.

The admin inbox shows open handovers across branches and recent confirmed receipts. Cashiers and managers see their branch records. Direct table writes and anonymous execution are prohibited. Stable operation IDs make retries safe without creating a second handover.

These records concern physical cash. They do not combine POS, transfers or customer credit with cash and do not confirm bank receipt.

## Salaries

`salary_payment_authorizations` separates admin approval from recording a completed payment. It supports branch employees with a configured salary, including cashiers and managers. Admin chooses the employee/month and approves the server-calculated amount with a note. For attendants, pending differences must be reviewed first; the existing payroll settlement transaction freezes approved deductions and determines net pay. Existing settlements can be used without marking them paid automatically.

Only an admin or the branch's cashier can record a payment against an approval. Primary-role managers cannot record salary payments. Cashier payments may use branch cash or bank transfer; admin payments may use admin cash or bank transfer. A receipt or transfer reference is required. The record retains approving and paying identities, payment source and server payment time. Unique employee/month and payment IDs plus row locks prevent duplicate approvals/payments. This screen records payments already made; it does not send money.

Historical payroll settlement status is not evidence of an actual payment. Review prior records before approving historical months.

## Cash reconciliation

Physical cash handovers reduce branch cash when recorded, including pending or flagged handovers. Admin confirmation does not subtract the amount again. Only branch-funded cash salaries reduce branch cash; admin-funded cash and bank transfers do not.

The added outflow term is shown in safe counts and CSV/text/visual shift exports. On saving a safe count, the server recomputes this term and corrects a stale client's expected balance. Existing receipts, interim drops, expenses and bank-deposit formulas are retained. New custody and salary writes require a live authenticated server session and are not queued as completed actions. Offline views may lack another person's latest activity; saving/synchronization reconciles the server term.

## Database and release

Apply `supabase/migrations/20261103151630_admin_cash_handovers_and_salary_payments.sql` after the existing migrations, including the 29 October cash review migration. It adds the two RLS-protected tables, RPCs, audit records, summary fields, the safe-count outflow column and the narrower daily-dip/cashier boundaries. No production records are fabricated or deleted.

Deploy the migration and matching app together after staging verification. Keep the migration as an additive change; reverting the UI does not justify deleting recorded custody or payment history. This work does not publish a website or Android release.

## Validation

Final result: 39 targeted Flutter tests and 14 database scenarios passed; application/test analysis is clean. The production entrypoint compiled successfully to `tmp/admin-roles-release-check/` as a compile check. This is not a configured production deployment or an Android release.

- `node scripts/test_admin_roles_database.mjs`: isolated PGlite migration and transaction tests; never connects to Supabase. Covers role/branch boundaries, named recipient, differences/resolution, retry conflicts, salary calculation/approval/payment, RLS, server cash reconciliation, attendant correction and admin deliveries.
- Flutter checks cover handover entry/retry retention, recipient-only review controls, cashier salary payment, responsive salary layouts at 320/390/1440 with 130% text, staff navigation and existing manager/cashier workflows.
- `flutter analyze --no-pub lib test` checks application and test sources.
- `test/admin_roles_preview.dart` is an isolated, debug-only visual preview with example records. It must never be packaged for production. Captures are under `output/admin-roles-2026-11-03/`.

The earlier audit's `₦1` deposit observation came from a fixture using a count where the backend supplies a currency amount. It was not a production currency-formatting defect. The new example uses a monetary deposit amount and the label now says bank deposits awaiting confirmation.

## Navigation follow-up

The shared `WorkspaceAppBar` removes redundant back arrows and their reserved leading space from main workspace pages. The sidebar or mobile navigation menu remains the primary navigation. A separately pushed form retains its original back callback and unsaved-entry guard; dialog Close controls and onboarding step navigation are unchanged. Root-page previews also omit a back arrow when there is no previous route.
