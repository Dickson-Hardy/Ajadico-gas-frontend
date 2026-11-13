# Cash counting, pending corrections and receipt audit — 29 October 2026

Release 1.0.12+13.

## Agreed behavior

If the attendant claims 50,000 but the cashier counts 48,000, the whole cash submission remains pending until the attendant corrects it. No money from that submission is credited to confirmed safe cash while it is flagged/pending. The cashier then recounts and confirms the corrected submission. A shortage/excess does not automatically become a salary deduction.

The back arrow previously navigated from shift review to cash reconciliation (cashier workspace) or the manager dashboard. It did not delete or cancel cash. The arrow is now hidden when shift review is the cashier's main screen, including a manager's cashier workspace; subordinate views retain navigation.

## Controls

1. Cash cards display the attendant's full name, every pump assigned to that shift, claimed cash, submitted time and review status. Multiple pump names are labelled Assigned pumps; the app does not invent a cash split between those pumps.
2. Count and review cash opens an empty Actual cash counted field. Matching counts offer Confirm cash received. Different counts offer Flag for correction and require an explanatory note.
3. Flagged cash remains pending with the cashier's count, difference and note visible. It cannot be accepted until the attendant resubmits it.
4. The attendant uses Correct and resubmit from My shift or My records. My records includes old/unverified cash submissions, so correction does not require an active shift. A correction amount and reason are mandatory.
5. Resubmitting only returns it to cashier review. A new matching count is required before acceptance.
6. Review history retains original claim, old/new claims, count, difference, notes, actor and timestamp. Existing accepted receipts retain their historical status; no count is invented for them.

If correction occurs after an unverified final handover, the pending cash delta is applied to that handover only when the cashier accepts the corrected cash. Generated totals/variance update together. The receipt and any linked unverified handover update in the same transaction. Stale devices cannot overwrite a corrected handover's cash declaration; verified handovers cannot be rewritten through this workflow. The ordinary final-shift discrepancy and payroll approval processes remain in place.

## Backend

Migration `20261029113139_cash_submission_count_review.sql`, SHA256 `f3a8641c894ea17ea1c5de24a5a75f1fe1e179f3a4cf22bd60b1307d201901d0`.

- `app_cash_submissions`: station-scoped receipts with attendant name, assigned pump names and permitted review history; attendants see their own receipts only.
- `app_review_cash_submission`: cashier/director or manager with cashier access; derives actor from session, checks station and revision, then flags or confirms based on counted amount.
- `app_correct_cash_submission`: owning active attendant only; flagged pending receipts, valid amount and explanation, revision check.
- Original claim, count, notes, correction flag/revision and pending handover delta are persisted on the cash record. Explicit CASH_FLAG, CASH_CORRECT and CASH_ACCEPT events are appended to existing read-only responsibility audit storage.
- Direct client changes to cash-review fields and acceptance are blocked. New submissions are pending. A stale device cannot replace accepted/corrected money.
- My records includes the owning person's cash submissions without exposing other staff's receipts.

All three RPCs reject anonymous execution. Existing branch and cashier-capability checks remain enforced. Migration applied and verified through the canonical private deployment ledger: 21 migrations, previous 20 hashes unchanged. Four existing original claims were preserved; no production demo transactions were created.

## Validation

- 96 Flutter tests passed in the final complete regression run.
- Nine isolated PGlite cash review scenarios passed: names/multiple pumps, access isolation, direct-write bypass prevention, pending shortage, owner-only correction after handover, once-only corrected acceptance, stale retries, enabled manager cashier, excess and zero correction, and immutable audit/no automatic payroll adjustment.
- Analyzer initially passed with no issues; final release analyzer result is recorded alongside build logs.
- Browser plugin unavailable; CUA/Playwright validated the actual cashier/attendant forms at 390px using example data. Initial Flutter DDC script load failed and recovered after reload; release rendering is checked independently.
- Evidence: `C:/Users/NEWUSER/.codex/visualizations/2026/10/29/cash-count-review/`.
- Existing Supabase advisor baseline remains: protected private PIN table without client policy, pg_net placement, existing public auth helper and leaked-password protection setting. New authenticated definer RPC notices are expected and actor/station checks are explicit. Guidance: https://supabase.com/docs/guides/database/database-linter

Production URLs, artifact hashes and package verification are recorded in `tmp/cash-review-release-manifest.json` after packaging. Android signing is verified; no device installation is claimed.

## Delivery status

The backend migration is deployed and verified. Web bundle and signed Android 1.0.12+13 are complete. Cloudflare web publishing is waiting for authentication: the CLI is currently signed into a different account, and the existing Ajadico project rejects it with error 10000. No suitable project token is configured. A request to sign into the account that owns the existing Ajadico Pages project is pending. The public website remains version 1.0.11+12 until that upload succeeds.

APK: `C:/Users/NEWUSER/Downloads/Ajadico-release-live-backend-20261029-181526.apk`, package `com.ajadico.energy`, versionCode 13, 66,491,683 bytes. SHA256 `05305ed291567ca2fabf2a75c8692c049c1327b6510e28e0ee7eeb8639407440`. Signature matches previous releases. All native cash-review feature markers are present; the web-only Install app label is correctly absent from the native build. Credential and QA-entrypoint exclusions passed.

Web ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.12-20261029-180743.zip`, SHA256 `c9afdf69564b4034bb247454004662a2deb87597887ea191e73283eead63f65d`. Main JavaScript SHA256 `0f923e63e1425819502616fc8b8939c974464225547340f83b1d9578de74f1a2`. Existing PWA manifest/icons remain intact. Final release analyzer: no issues found.
