# Design QA - operational forms, 27 October 2026

final result: passed

## Source and scope

Source visual truth: `docs/design/2026-10-26/ajadico-onboarding-guided-setup.png`
(1487 x 1058). Saved direction: `docs/design/2026-10-26/DIRECTION.md`.
This is an extension of the selected visual language to six existing operational
screens, not a pixel clone of station onboarding. Different fields, tank gauges,
role restrictions, approval states and existing save operations are intentional.
The official logo is retained. Guidance describes the task; it is not a new
navigation menu or an assertion that a workflow step has been completed.

## Browser evidence

Evidence directory: `C:/Users/NEWUSER/.codex/visualizations/2026/10/27/ajadico-forms/`.
Local URL: `http://127.0.0.1:58746/?screen=forms`.
Browser: Codex in-app browser through CUA; no external Playwright fallback.
All captures are actual Flutter widgets with isolated example data, no live
account, no production writes and no example equipment provisioned.

Desktop viewport override requested 1280 x 900; the browser content capture is
1280 x 875 pixels. Mobile override and capture are 390 x 844. Density is 1, with
no density conversion. The comparison board fits source
and implementation proportionally into separate labelled 790 x 580 regions;
there is no claim of a matched task, viewport or 1:1 pixel overlay.

- Full-view source/render comparison: `direction-comparison.jpg`.
- Desktop: `desktop-dips.png`, `desktop-delivery.png`, `desktop-expense.png`,
  `desktop-prices.png`, `desktop-cash-count.png`, `desktop-closing.png`.
- Four-screen desktop overview: `desktop-forms.jpg`.
- Mobile: `mobile-dips.png`, `mobile-delivery.png`, `mobile-expense.png`,
  `mobile-prices.png`, `mobile-cash-count.png`, `mobile-closing.png`.
- Mobile overview: `mobile-forms.jpg`.
- Focused final phone input: `mobile-dip-fields-final.png`; full-width measured
  litres and optional stick-height controls remain readable with fixed actions.
- Help expanded: `mobile-help.png`; its scroll is bounded on short viewports.
- Validation: `delivery-validation.png`; incomplete delivery stays on details
  and requests the supplier instead of advancing or submitting.

## Comparison history and findings

1. P2: the horizontal official logo exceeded its 214 px sidebar content width.
   Fixed with a scale-down FittedBox. Post-fix `desktop-dips.png` shows the full
   brand lockup. Price control regression subsequently passed.
2. P2: counted-cash label and value collided at 320 px. Replaced that row with a
   wrapping layout. All six screens pass the 320/390/1280 layout sweep.
3. P2: the dip fields used a desktop row on phones. They now stack below 600 px;
   numeric differences wrap rather than clipping. `mobile-dip-fields-final.png`
   and the entered-dip tests at each viewport verify the correction.
4. P1: the scroll position inside expanded mobile help shared the expansion
   state's storage key, causing a boolean/double restoration error. Assigned a
   separate scroll key. The final three responsive tests exercise open/close
   and scrolling on all six forms and pass.
5. P2 content: lengthy dip/expense explanations and a backend-specific save
   notice obscured the business meaning. Replaced them with measured versus
   calculated stock, approval guidance and the actual cash-balance outcome.
   Existing thresholds, permissions and data handlers remain unchanged.

No actionable P0/P1/P2 findings remain in this six-screen scope.

## Required fidelity surfaces

- Typography: existing readable Roboto theme, 28 px mobile and 34 px desktop
  task headings, restrained teal eyebrow and legible supporting copy. Original
  field labels remain associated with their controls; longer copy wraps.
- Spacing/layout: pale 270 px desktop station guide, calm main form, borders and
  modest corners. Phone guide collapses to one help row, fields use the screen
  width, and footer actions remain outside the form scroll. Existing forms stay
  intact rather than moving data into a new replacement flow.
- Color/tokens: existing shared teal, forest ink and neutral surfaces; status
  colors retain text/icons, with disabled price action visibly distinct.
- Assets: real project logo, existing Material icons and existing tank gauge.
  No generated brand replacements, fake screenshots or new decorative assets.
- Copy: plain English introductions, notes and approval headings; operational
  terms such as nozzle and waybill remain where staff need them. Existing
  unresolved bank/payment rules are not redefined by this visual refresh.

## Functional checks

Flow: preview menu -> existing form -> form input or validation -> back to menu.
All six screens were opened on desktop and phone. Delivery validation was
exercised, mobile help expanded/collapsed, and entering 8200 L against 8420 L
calculated stock showed an unsaved -220 L difference. No Save action was used
in the browser. Final browser error/warning query returned an empty list.
The earlier Flutter viewport-meta warning was framework startup noise and
cleared on restart, not an application failure. Preview startup was slow but
was verified after the loading screen resolved.

`tmp/supporting-screens-all-passing.log`: 21 tests passed before the final
phone dip-field adjustment (smoke, control integrity, cash reconciliation and
responsive coverage). `tmp/supporting-screens-final-responsive-pass.log`:
all 3 responsive tests passed after that adjustment, including entered dips.
`tmp/supporting-screens-analysis-final.log`: no issues found.

## Remaining limits / P3 polish

The selected source is a desktop onboarding screen; phone layouts and operational
content are intentional adaptations. Some inherited compact labels and button
phrasing can be refined further. Browser QA used fixtures rather than a live
manager sign-in; receipt upload, actual submissions and native device keyboard
behavior were not exercised. Android installation is not implied by browser QA.
The previous release's report is archived under
`docs/design/2026-10-26/tank-connections/design-qa-release.md`.
