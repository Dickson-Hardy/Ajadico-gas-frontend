# Current design QA: guided setup and tank connections

This review supersedes the earlier enhancement review for the station-entry screen. The earlier deployed restyle did not reproduce the selected full-page station form; that gap is now corrected.

## Selected station form

Source: `docs/design/2026-10-26/station-correction/selected-reference.png` (1487 × 1058).
Rendered form: `docs/design/2026-10-26/station-correction/desktop-final.jpg` (1487 × 1058 CSS/capture pixels).
Combined comparison opened and inspected: `station-correction/comparison-final.jpg`.

The rendered form has the pale guided sidebar, wide station-name/code/location form, fixed/connected tank choices, right-side Up next panel and working footer actions. It replaces the old small station-entry dialog in the existing workflow. Individual full-size screenshots were inspected as well as the combined comparison.

Intentional differences: retain the official app logo and all seven existing setup steps, including approval rules and station sign-in, rather than remove features to imitate the concept's six milestones. Step numbering and the next-task panel follow the real workflow. This is not an exact pixel-match claim. Minor remaining differences in typography and progress-line decoration are P3 polish.

## Mobile connection workflow

Actual real-widget local preview, using isolated example data: `http://127.0.0.1:58745/?screen=connections`.
Captures at 390 × 844: `tank-connections/mobile-connection.jpg` and `tank-connections/mobile-pms-connection.jpg`.
Combined evidence opened and inspected: `tank-connections/mobile-products.jpg`.

The mobile form uses the approved teal, neutral surfaces, readable labels and a single primary save action. Current supplying tank and pump count are visible above the editable details. Choosing PMS shows only its tanks and connection; choosing AGO shows only its tanks and connection. The two screenshots show four example tanks in two separate product groups; these examples were not created in production.

The connection workflow is a new extension of the approved design language, not a claim that the station-form reference depicted this exact mobile screen. The pump list scrolls above the pinned actions. Automated checks also cover a 320-pixel layout, a three-tank DPK group, target selection restricted to its group and absence of attendant switching controls.

## Issues corrected and validation

- Fixed desktop branding overflow and footer overflow under test fonts.
- Changed narrow meter-summary rows to wrap rather than overflow.
- Kept existing unsaved station-form and new connection-form protection.
- Preserved full shift meter totals when routing changes.
- Source station-form tests, connection tests, attendant ledger tests and corrected navigation tests pass; static analysis reported no issues.
- Database validation is separate: 33 scenarios pass, including switch allocation, amendments and preservation of historical handover periods. See `docs/TANK_CONNECTIONS_2026-10-26.md`.
- Browser console reported no errors for the connection preview.

final result: passed for the corrected existing-screen layout and mobile connection workflow. Authenticated live operational acceptance and physical valve switching were not performed with real station data.
