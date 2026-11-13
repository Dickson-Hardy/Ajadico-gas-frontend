# UI enhancement QA — 26 October 2026

Scope: apply the approved visual direction to existing screens, preserve their controls and workflows, and simplify English. This is an adaptive enhancement, not a pixel-for-pixel replacement of the conceptual images.

## Evidence

Source images are in `docs/design/2026-10-26/`. Rendered evidence and combined comparisons are in its `implemented/` folder:

| Screen | Source | Rendered viewport | Combined evidence |
| --- | --- | --- | --- |
| Onboarding | `ajadico-onboarding-station-overview.png` | 1440 × 1024 | `desktop-comparison.jpg` |
| Attendant | `proposal-attendant-shift-tablet.png` | 834 × 1194 | `attendant-comparison.jpg` |
| Cashier | `proposal-cashier-verification-desktop.png` | 1440 × 1024 | `desktop-comparison.jpg` |
| Manager | `proposal-manager-overview-phone.png` | 390 × 844 | `manager-comparison.jpg` |

Sources and renders were opened and viewed together in combined comparison images, scaled proportionally without browser chrome. Full-size renders were also inspected to check readable labels, meter digits, stock columns and action placement. `manager-stock-phone.jpg` records the stock section after scrolling.

Source pixel sizes: onboarding/cashier 1487 × 1058; attendant 1049 × 1500; manager 853 × 1844. Browser captures use the CSS viewport sizes in the table at one captured pixel per CSS pixel. Comparison canvases proportionally contain each complete image; the different aspect ratios are retained rather than stretched.

State differences: onboarding is an empty station list rather than the concept's populated station; attendant has no recorded payments; cashier intentionally lacks payment evidence; manager includes additional existing status rows, action shortcuts and low-stock conditions. Debug ribbons, offline preview status and example records are local QA state. These differences preclude claims of exact visual equivalence.

## Findings and fixes

- P1: onboarding step-rail ink needed a Material ancestor. Fixed; navigation and responsive tests pass.
- P1: price-screen status chips overflowed after clearer wording. Replaced their horizontal row with wrapping layout; the price-integrity test passes.
- P2: filled buttons still used default compact pill styling. Added the shared teal, modest-radius, 48-pixel minimum-height style; the six focused layout tests pass after this change.
- P2: manager attention labels wrapped too early because badges took most of the row. Gave labels more space and right-aligned badges; revised phone capture was viewed again and preserves the full label text.

## Intentional adaptations

- Retain seven onboarding steps and actual Ajadico branding; do not remove approval rules or sign-in setup to imitate a smaller concept navigation.
- Retain cashier filters, sort, physical-cash checkboxes, detailed meter review, evidence and earlier cash handovers. The desktop queue adds navigation alongside those existing controls.
- Retain separate attendant cash/payment/expense/handover sections and manager charts, tank gauges, statuses and quick actions. Some detail therefore requires scrolling compared with the simplified concepts.
- Do not display a combined manager/cashier role that the current account model does not support. Do not present receipt evidence as bank confirmation.

## Verification

- Full Flutter suite: 70 tests passed (`tmp/ui-refresh-final-suite.log`).
- After final filled-button/attention-spacing changes: all six focused onboarding, attendant, cashier, manager and workspace tests passed (`tmp/ui-refresh-theme-check.log`).
- Final static analysis: no issues found (`tmp/ui-refresh-final-analysis.log`). Whitespace checks on the main edited sources pass.
- Browser: attendant closing-readings action opened the real meter form; cashier queue selection changed the selected account; verification remained disabled for missing evidence; manager review shortcut opened the real verification screen. Captures include `attendant-closing-action.jpg` and `manager-review-action.jpg`.
- Local isolated fixture only; production data and backend contracts were not changed in this UI pass.

final result: passed for the existing-screen enhancement scope. No exact pixel-match claim is made. The supporting screens received shared component styling and copy improvements; they are not claimed as individually matched versions of every concept.
