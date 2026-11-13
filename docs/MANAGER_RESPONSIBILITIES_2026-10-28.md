# Manager responsibilities

Final release: 1.0.8+9

Managers record a fresh morning dip for every active tank at their station. Missing dips show a reminder and never block sales or opening a shift. The reminder stays visible in both Manager and Cashier workspaces.

## Cashier access

The director can enable **Also works as cashier** when adding a manager, or use **People & access → manager actions → Cashier access** for an existing manager. Existing managers start with this option off. No account was automatically granted cashier access during deployment.

Enabled managers use the workspace selector at the top of the app. They keep the same account, PIN, manager identity and station. Switching away from unfinished entries prompts them to keep editing or discard those entries. Removing the permission closes an open Cashier workspace when the app refreshes the permission; the backend rejects subsequent cashier writes immediately.

The phone's Back button and the customer-account Back button use the active workspace's home screen. Discarding unsaved work requires one confirmation.

Cash counts, cash handovers for bank deposits, credit repayments, shift handover review and cash-drop acknowledgement require cashier authority. Managers retain their operational responsibilities for dips, deliveries and management review. The server checks active status, station membership and the director-granted capability. A separate immutable audit records both the actor's primary role and the responsibility used for cash operations.

Permission changes require a successful server save. Offline staff onboarding retains the requested capability in the director's outbox and remains pending until the server accepts the staff record.

## Daily dip status

- The business day follows Lagos time, including at midnight.
- A tank's setup values, stock refresh, delivery measurement or supply switch do not complete the manager's daily dip.
- A saved local measurement shows **waiting to sync**, separately from server confirmation. Another person's local outbox does not count as the signed-in manager's pending measurement.
- The server keeps the measurement time and manager identity. Retrying an existing dip does not create another stock movement. Uploading an older measurement does not replace a newer measured stock value or turn yesterday's check into today's check.
- New measurements store an explicit UTC timestamp; the app also normalizes legacy local timestamps when replaying its outbox.

The migration is `20261028084159_manager_cashier_and_daily_dips.sql`. It adds the manager capability, protected permission RPC, write guards, responsibility audit and separate measurement/daily-audit timestamps. Historical readings with no reliable manager attribution are not presented as a completed morning check.

## Verification

The complete 85-test Flutter suite and 36 isolated PostgreSQL regression scenarios passed. The subsequent app-only navigation correction also passed the targeted workspace/cashier regressions and all six manager-responsibility tests, including system Back and a single discard confirmation at 320px, 390px and 1440px. Static analysis of the final correction reported no issues. Real browser interaction checks covered switching workspaces, opening the dip form from the reminder, saving an example measurement offline and opening the director's checkbox. Browser checks used isolated local fixtures without initializing the production backend.

Desktop browser evidence used 1280×720; mobile evidence used 390×844. Widget interaction tests also covered 320px width. No application console errors were observed. Flutter's existing viewport-meta replacement warning appeared in the debug preview.

## Initial web publication and backend

- Production: https://ajadico-gas.pages.dev/
- Immutable deployment: https://bd2441df.ajadico-gas.pages.dev/
- Both endpoints report version 1.0.7, build 8, with JavaScript SHA-256 `2a4bcad7df45b235f93e28b100d5277fe6831d3718b5f14a7ae0d8213ddd5fa6`, matching the local production bundle.
- Web ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.7-20261028-105422.zip`; SHA-256 `639a0690f8a641eda373e1677cf96d16b803e7a95a2f6a60726bef3c64aae8ae`.
- Supabase migration applied successfully. The private deployment ledger now contains 19 migrations; the new migration's SHA-256 is `64dae34cfb27c195be38248b0ad8a1d7a25c37fd7aff12088f4b9386746a6351`.
- Production readback confirms anonymous callers cannot execute the permission setter, clients cannot directly update the daily-dip timestamp, and the responsibility audit has RLS enabled.

The post-deployment advisor adds the expected authenticated-callable security-definer notice for the director-checked permission RPC. Its authenticated entry point is intentional; anonymous execution is revoked. See the [Supabase RPC advisory explanation](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable). Existing project notices remain for [extension placement](https://supabase.com/docs/guides/database/database-linter?lint=0014_extension_in_public), existing authorization helpers and [disabled leaked-password protection](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection); this feature does not change those settings.

## Final 1.0.8 web release

The final artifacts supersede the initial 1.0.7 web publication above.

- Production: https://ajadico-gas.pages.dev/
- Immutable deployment: https://5542d406.ajadico-gas.pages.dev/
- Both endpoints report version 1.0.8, build 9, with JavaScript SHA-256 `474be47a9c1f4086f46dbccb532eb5d74da07975658eff577762d5458c52a731`, matching the local production bundle.
- Web ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.8-20261028-123048.zip`; SHA-256 `221b827534f3e782fb4ba2a87ba0f2c00eb2360c349bf3cc49d9374efd814308`.
- The final live sign-in page was reloaded and rendered successfully. Selecting Staff PIN revealed the assigned-station control; no credentials were entered and no sign-in was attempted. The production console contained no errors or warnings.

The Browser plugin was unavailable. Browser checks used the in-app browser's CUA and Playwright controls. Screenshots are saved outside the repository under `C:/Users/NEWUSER/.codex/visualizations/2026/10/28/ajadico-manager-responsibilities/`. A Browser plugin installation would provide a fuller dedicated workflow for future UI checks.

## Final Android package and migration audit

- Android APK: `C:/Users/NEWUSER/Downloads/Ajadico-release-live-backend-20261028-124119.apk`.
- Package: `com.ajadico.energy`; version name `1.0.8`; version code `9`; size 65,672,483 bytes.
- APK SHA-256: `f4bac9cf3e1acf979f546c6ea682cc286e961574f2d246778b602ad4eada9aae`.
- Signature verified. Certificate SHA-256: `352595663d3a78553d2259346373640396a55f3421e071f0f4ec4107bf3bfb32`, matching the previous release.
- Production backend and all new feature markers were found in the APK. The scan found no known server credentials, credential files or QA entry point. The Downloads copy matches the build output byte for byte.
- Final migration audit: all 19 local SQL files match the production deployment ledger by filename and SHA-256, with no pending or mismatched migration.

Device installation and real-account sign-in are not part of the recorded checks. The final machine-readable release manifest is `tmp/manager-release-manifest.json`.
