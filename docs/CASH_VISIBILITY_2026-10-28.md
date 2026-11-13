# Submitted cash visibility fix — 28 October 2026

Version 1.0.10+11 fixes cash submissions missing from the cashier/manager review screen.

## Cause

The cash read embedded `profiles(full_name, display_name)` without a relationship hint. `interim_cash_drops` has two foreign keys to profiles: `attendant_id` and `acknowledged_by`. PostgREST rejected the ambiguous embed with HTTP 300 / PGRST201. The repository swallowed that error and returned an empty list, which replaced the cash ledger in state.

Read-only production inspection found four saved cash submissions, all pending confirmation. No cash records were changed by this fix.

## Change

The read now explicitly uses `profiles!interim_cash_drops_attendant_id_fkey(full_name, display_name)`, preserving each attendant's name. A failed read raises an error; state keeps the previous list and shows a retry message in both review-screen layouts. The pending section now says "Cash submitted - awaiting confirmation" in simpler English.

The existing permissions and confirmation steps are retained. Managers use cashier review only when enabled to work as cashier.

## Verification

A zero-row live API check reproduced PGRST201 with the old query. The corrected query resolves the relationship; anonymous access remains denied (401 / 42501), as expected. Authenticated loading and four pending rows are covered by isolated HTTP and mobile widget tests. Cashier acceptance tests cover receipt acknowledgement and verification gating.

No database migration was required. Final build hashes, version and deployment checks are saved in `tmp/cash-visibility-release-manifest.json`.

## Release validation — 29 October 2026

All 95 Flutter tests passed. Static analysis found no issues. The four-submission repository test checks the exact attendant relationship hint and station filter. A separate failure test checks that a PostgREST failure is surfaced; the mobile widget test confirms that all four pending submissions appear before any final handover.

The production source is frozen at version 1.0.10+11. Build artifacts and deployment verification are recorded below after packaging.

## Where to find cash

Refresh the published app, choose the cashier workspace, and open Shift verification (the Verify shift accounts screen). Pending amounts appear at the top under Cash submitted - awaiting confirmation. Count physical cash before using Accept Cash. This list is available while attendants are still selling; they do not need to submit final handover first.

A manager must have the administrator-enabled cashier responsibility to accept cash in that workspace. The fix does not change those permissions.

Mobile preview evidence (example data): `C:/Users/NEWUSER/.codex/visualizations/2026/10/29/cash-visibility/pending-cash-mobile.png`.

## Published web release

- Production: https://ajadico-gas.pages.dev/
- Deployment: https://67143d9d.ajadico-gas.pages.dev/
- Version: 1.0.10+11.
- JavaScript SHA256: `4220dd1c884e1160abc4c236b422e9efeb019f6e308a8e89fca1ae53204a6b55` (matches local on both URLs).
- Web ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.10-20261029-102949.zip`.
- ZIP SHA256: `60a71bae1ccb1a192896403e3e1fdb1166db921832d75225254211faded187c0`.
- Production sign-in renders without browser warnings or errors. No QA fixtures or known server credentials are in the release bundle.

## Android release

- Signed APK: `C:/Users/NEWUSER/Downloads/Ajadico-release-live-backend-20261029-103939.apk`.
- Package `com.ajadico.energy`, versionName 1.0.10, versionCode 11, 66,458,911 bytes.
- APK SHA256: `a0ba6e2fd837a3eb103aac5a3372b14131ff6078b50227f41eb8910d1c7df675`.
- Signing certificate SHA256: `352595663d3a78553d2259346373640396a55f3421e071f0f4ec4107bf3bfb32`, matching the prior release.
- New cash-query and retry feature markers, backend configuration, credential exclusion and QA-entrypoint exclusion all verified. No device installation is claimed.
