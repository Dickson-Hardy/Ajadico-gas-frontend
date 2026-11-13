# Design QA - remaining operational screens, 27 October 2026

final result: passed

## Source and scope

Source: `docs/design/2026-10-26/ajadico-onboarding-guided-setup.png` (1487 x 1058).
Approved rules: `docs/design/2026-10-26/DIRECTION.md`. This is a continuation of
that visual language across existing screens, with the official project logo,
existing Material icons, actual forms and actual business rules retained.
Different task content, operational status colors and screen-specific controls
are intentional adaptations; no exact pixel cloning is claimed.

Ten surfaces: staff access, customer credit, bank-deposit confirmation, company
reports, pay/shift differences, credit sale, non-sale fuel, shift expenses, final
handover and bank-deposit preparation. The latter keeps its existing Dialog/PopScope
contract while using the full-page responsive form layout.

## Rendered evidence

Browser: Codex in-app browser, controlled through CUA. No external browser or
Playwright CLI fallback. Live-restart preview failed its debugger handshake;
a standalone debug build of the same test entrypoint resolved the failure.
Verified local URL: `http://127.0.0.1:58747/?screen=remaining`.

Evidence: `C:/Users/NEWUSER/.codex/visualizations/2026/10/27/ajadico-remaining/`.
Each PNG is an actual browser capture of the real widget with isolated examples.
No Supabase sign-in, real record submission, upload or production seeding was used.

- `direction-comparison.jpg`: source and staff-screen capture in the same board,
  proportionally fit to labelled 790 x 580 regions. This compares composition
  and shared visual language across different tasks, not an overlay.
- `desktop-admin-overview.jpg`: the five management screens together.
- `desktop-{staff,credit-customers,deposit-review,reports,payroll}.png`: 1280 x 720
  content captures at density 1; requested desktop override was 1280 x 900.
- `desktop-{credit-sale,fuel-return,pump-expense,handover,bank-preparation}.png`:
  desktop captures after explicitly resetting the viewport for this group.
- `mobile-{staff,credit-customers,deposit-review,reports,payroll,credit-sale,
  fuel-return,pump-expense,handover,bank-preparation}.png`: 390 x 844, density 1.
- `mobile-overview.jpg`: all ten phone captures assembled without stretching.
- `mobile-preview.jpg`: customer credit, final handover and deposit preparation.
- Focused bank flow: `deposit-validation.png`, `mobile-bank-proof-step.png`,
  `mobile-bank-proof-validation.png`. Input/evidence labels and footer actions
  are readable at original phone size; both preparation and proof retain guards.
- `mobile-add-staff.png` records the expected station-required guard. Fixtures
  have no loaded station directory, so the actual add-staff form was not opened
  in this browser session. Do not claim that positive flow was browser-verified.

## Comparison history / fixes

- P2 staff selector overflow at desktop content width: expanded the role dropdown
  within its existing bounded control; all selections/handlers remain unchanged.
- P2 credit and deposit-review station labels collided on phones: moved station
  context below the heading. The 320/390 layout checks and phone captures pass.
- P2 salary station selector overflow at 320: allow the dropdown to fill its
  bounded container. No filter behavior changed.
- P2 reports view chooser shrank labels to fit: replaced the fitted segmented
  row with wrapping ChoiceChips, using the same four values and selection state.
- P2 new credit/expense forms advertised Saved locally before saving: removed the
  unconditional status chrome; actual submission/offline statuses remain intact.
- P2 content density: use plain task headings, approval explanations, handover
  instructions and measured business outcomes. Shortages require review before
  pay deductions; cash handover is explicitly distinct from bank receipt.

No actionable P0/P1/P2 issue remains in this scope. Evidence preceded one final,
wording-only correction to the credit-sale sidebar: it now requests litres and
vehicle details, without suggesting a separate authorisation-reference field.
The signed-requisition requirement remains in the following guidance and form.
This correction does not change layout, inputs or handlers.

## Required fidelity surfaces

- Typography: shared Roboto theme with 28 px phone/34 px desktop task headings,
  readable supporting copy and consistent field styling. Important task text
  wraps rather than being scaled down. Some inherited compact labels remain P3.
- Spacing/layout: pale 270 px desktop station guide, generous content spacing,
  modest corners and restrained borders. Mobile uses collapsible bounded help
  and stacked controls. Existing tables become their existing mobile cards;
  report choices wrap. List screens do not gain a meaningless fixed save footer.
- Colors/tokens: shared teal and deep ink on neutral backgrounds. Existing bank
  blue and status colors remain semantic, supported by labels and icons.
- Assets: supplied official logo and existing Material icons; no fake avatars,
  generated brand replacements, rasterized forms or decorative substitute art.
- Copy: clearer headings and approval meaning. Existing evidence, customer debt,
  account balances, payroll review and bank-receipt distinctions are retained.

## Interaction and regression proof

Flow: preview menu -> existing screen -> input/control or guard -> back/menu.
All ten screens opened at both desktop and phone sizes. Deposit preparation
rejects empty amounts; an example amount/bank advances to proof; missing teller
reference prevents review. Closing the dirty draft asks for discard, and the
example draft was discarded. No final Save action or photo upload was used.
The final browser warning/error query returned an empty list.

`tmp/remaining-screens-final-regressions.log`: 24 tests passed, including all ten
screens at 320, 390 and 1280 widths, expanded guidance and scroll, populated
credit/mobile report views, repayment validation, role denials, staff dialogs,
shift-adjustment review, smoke flows and navigation.
`tmp/remaining-screens-final-analysis.log`: no issues found.

## Remaining limits / P3

The browser session uses fixtures, not real sign-in or a native Android device.
Actual receipt upload, final writes, every long account/name combination, native
keyboard behavior and all utility confirmation dialogs were not exercised in the
browser. Existing compact deposit lifecycle chips scroll horizontally. Some
legacy field labels can be refined further without blocking this rollout.

The earlier six-form QA report is archived at
`docs/design/2026-10-26/implemented/design-qa-operational-forms-2026-10-27.md`.
