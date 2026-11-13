# Remaining main screens - release 1.0.6, 27 October 2026

Version **1.0.6 (build 7)** is published at https://ajadico-gas.pages.dev/.
Immutable deployment: https://ff645e27.ajadico-gas.pages.dev/.
Both hosted `version.json` files report 1.0.6/build 7 and both JavaScript bundles
match the built SHA-256 `9ff055b8dc71c929c47ecf15f1b1b5d5792a5999f4585f203bd5af724dd1111c`.

## User-visible changes

Ten existing surfaces now share the approved guide, readable task headings and
responsive controls: staff access, customer credit, deposit confirmation, company
reports, salary/shift differences, credit sale, fuel returns, shift expenses,
final handover and cash-deposit preparation. Mobile report choices wrap, the
staff/salary selectors fit narrow screens, and deposit preparation uses the
full-page form with persistent actions. New entry forms no longer advertise a
saved state before saving.

Forms, evidence requirements, role restrictions, approval decisions, calculations,
unsaved-work checks and backend handlers remain in the existing screens. Cash
handover is separate from bank confirmation. Shortages require review before
salary deductions. No migration or production fixture was required.

## Verification

- `tmp/remaining-screens-final-regressions.log`: 24 tests passed, covering all ten
  surfaces at 320/390/1280, populated phone credit/report views, repayment
  validation, staff dialogs, role denials, adjustment reviews and smoke flows.
- `tmp/remaining-screens-final-analysis.log`: no issues found.
- All ten real widgets captured on desktop and phone; deposit amount/proof
  validation, progression to the proof step and dirty-draft confirmation were
  exercised without final submission. No live record or evidence upload used.
- Root `design-qa.md`: passed. Coverage and limits are recorded in
  `SCREEN_UI_COVERAGE_2026-10-27.md`. Some inherited compact labels and horizontally
  scrolling lifecycle chips remain P3; every utility dialog is not claimed tested.
- Final web and Android scans found public backend settings, the new screens and
  the final credit-guidance correction, with no configured server secret,
  credential file or debug preview entrypoint.
- Existing Cupertino-font/Android-toolchain warnings remain in build logs; no
  dependency/toolchain upgrade was mixed into this presentation change.

## Distribution

- Signed APK: `C:\Users\NEWUSER\Downloads\Ajadico-release-live-backend-20261027-225025.apk`; 65,639,715 bytes.
- APK SHA-256: `fe1d85850e7bf274a82bcd1e878f5e7a8fc35ec68ca4eb90debbf680b327883c`.
- Application `com.ajadico.energy`, versionName 1.0.6, versionCode 7;
  arm64-v8a, armeabi-v7a and x86_64.
- Signature verified; certificate SHA-256 `352595663d3a78553d2259346373640396a55f3421e071f0f4ec4107bf3bfb32` matches the prior release.
  The Downloads copy matches the workspace artifact. No install/store upload.
- Web ZIP: `C:\Users\NEWUSER\Downloads\Ajadico-web-v1.0.6-20261027-224819.zip`; 14,335,267 bytes, 35 compiled files.
- ZIP SHA-256: `d63d211b3f956e47d76ef2e309aa806057074d01bce412d2311e557bfcebf71f`. Root index, headers, redirects and ZIP integrity
  were verified.

## Local example-data preview

http://127.0.0.1:58747/?screen=remaining uses a standalone debug build of the real
widgets with isolated examples. It does not initialize a production login or
provision its examples. The live-restart debugger had timed out, so the standalone
preview was used for browser QA. Its screenshots precede one final wording-only
credit-guide correction, explicitly recorded in `design-qa.md`.
