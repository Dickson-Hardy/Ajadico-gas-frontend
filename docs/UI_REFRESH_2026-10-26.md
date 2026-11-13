# Existing-screen UI refresh — 26 October 2026

The approved design direction enhances the existing Flutter application. Existing screens, forms, navigation callbacks, permissions, calculations and backend operations remain in place.

## Changes

- Onboarding: all seven steps remain. A desktop step rail and a mobile step selector show progress. Descriptions use plain English. Station setup, approval rules, staff sign-in and review remain separate steps.
- Attendant: assigned nozzles, opening and closing readings, and the next shift action appear first. Cash submissions, POS and transfers, credit, expenses, fuel returns, final handover and totals remain available.
- Cashier: a desktop account queue accompanies the existing review form. Selecting an account uses the existing unsaved-note guard. Filters, sorting, payment checkboxes, evidence, cash handovers, review notes and unresolved status remain. The verify button reflects the existing verification blocker and explains why it is unavailable.
- Manager: attention items precede the existing charts and detailed sections. A stock snapshot compares calculated stock with the last saved physical dip. Original tasks, tank details, expense review, export and deposit actions remain.
- Shared styling: restrained teal, forest navigation, neutral surfaces, clear section headings and consistent filled buttons. Supporting screens use clearer wording for staff access, prices, stock, cash counts, deposits and approvals.

## Boundaries

This change does not alter business calculations, role permissions, migration history, bank-confirmation rules or production data. Receipt evidence is not presented as confirmation that bank funds arrived. The concept's combined manager/cashier role label is not added to the single-role user model.

The preview entrypoint `test/ui_refresh_preview.dart` uses isolated example data and is prohibited in release mode. It is not a production build or a replacement app.

Screenshots and comparisons: `docs/design/2026-10-26/implemented/`.
Visual review: `design-qa.md`.

The UI edit was subsequently authorised for release. See `DEPLOYMENT_2026-10-26.md` for the current website and Android distribution status.


## Continued implementation — 27 October 2026

Six existing task screens now use the guided visual direction: tank dips, fuel
receiving, station expenses, fuel prices, safe cash counts and closing meter
readings. A pale station guide appears on wide screens. On phones it becomes
an expandable, scrollable help panel; the existing form and footer actions stay
in the workspace. The real company logo and shared theme are retained.

Introductions and supporting explanations use plain English, including measured
versus calculated stock, litres received and approval requirements. All existing
inputs, save callbacks, confirmation dialogs, validation, photo evidence,
permissions and cash/stock calculations remain in their existing screens.

This continuation changes presentation only and requires no database migration.
The debug-only `?screen=forms` preview opens all six real widgets using isolated
example equipment. It does not authenticate against or write to production.

The continued screen update is published in 1.0.5/build 6. Current release evidence: `DEPLOYMENT_2026-10-27.md`.
