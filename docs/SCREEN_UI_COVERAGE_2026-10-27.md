# Main-screen UI coverage - 27 October 2026

The approved direction enhances the existing Flutter screens. No original screen
or business workflow was deleted. Coverage records distinguish an implementation
pass from testing every possible account, record state and confirmation dialog.

| Screen group | Release | Verification |
| --- | --- | --- |
| Sign-in, role entry and shared application navigation | Earlier refresh | Existing login, smoke and role checks retained |
| Company onboarding and guided station entry | 1.0.4 | Real seven-step setup, desktop/mobile form comparison and setup regressions |
| Attendant, cashier verification and manager workspaces | Earlier refresh | Existing real workspace navigation, review gates and responsive regressions |
| Product tank connections and supplying-tank switch | 1.0.4 | Dynamic products/groups, manager authority, meter cutoffs and database allocation tests |
| Tank dips, delivery, station expenses, fuel prices, cash counts and closing readings | 1.0.5 | Desktop/phone captures and responsive/control regressions |
| Staff directory and access | 1.0.6 | Desktop/phone directory, filters, inherited station-required guard and existing staff-dialog regressions |
| Customer credit and repayments | 1.0.6 | Desktop/phone populated accounts and repayment validation regression |
| Bank-deposit confirmation | 1.0.6 | Desktop/phone register and existing Director-only confirmation/role checks |
| Company reports | 1.0.6 | Wrapping report choices, phone report views and existing report/navigation checks |
| Pay and shift differences | 1.0.6 | Desktop/phone layout, 320px station filter and existing review controls |
| Credit sale, fuel returns and shift expenses | 1.0.6 | Desktop/phone forms, evidence gates, removed premature saved status, adjustment/role regressions |
| Final shift handover | 1.0.6 | Desktop/phone totals and gate display, handover/navigation regressions |
| Cash-for-deposit preparation | 1.0.6 | Full-page desktop/mobile, amount validation, progression to proof, reference/evidence guard and dirty-draft confirmation |

The main screens identified in the conversation now have an implementation pass.
Existing utility dialogs (export/print, photo preview, PIN reset, confirmation and
security unlock) retain the shared theme and existing behavior. This record does
not claim that every utility dialog, native keyboard state or real production
submission has been visually exercised. Browser examples were isolated; they
were not written into the production database.

See root `design-qa.md`, the 1.0.5 deployment record, and
`REMAINING_SCREENS_2026-10-27.md` for evidence and release artifacts.
