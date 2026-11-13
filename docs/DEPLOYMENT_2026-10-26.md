Current release: **1.0.5 (build 6)**. See [27 October release](DEPLOYMENT_2026-10-27.md).

# Ajadico release 1.0.3 (build 4)

Subsequent release: **1.0.4 (build 5)** includes the corrected guided station form, mobile product tank connections and server stock-allocation fixes. See `TANK_CONNECTIONS_2026-10-26.md` for the current live site, signed APK, web ZIP and migration verification. The records below describe the earlier 1.0.3 release.

The user authorised deployment of all current changes after approving the existing-screen UI enhancement.

## Website — deployed and verified

- Production: https://ajadico-gas.pages.dev
- Immutable deployment: https://26ab7b11.ajadico-gas.pages.dev
- Cloudflare Pages project `ajadico-gas`, production branch `main`.
- Built in release mode from `lib/main.dart`; the local QA entrypoint was not published.
- Both URLs return version `1.0.3`, build `4`, and HTTP 200.
- The hosted `main.dart.js` matches the verified local build, SHA-256 `91da6ce05e5229e1ded9e5f15a0d7e45413c76968303a36a0dc8588542f4e648`.
- The root retains `Cache-Control: no-store`, `X-Content-Type-Options: nosniff` and `X-Frame-Options: DENY`.
- Browser check: the production sign-in method chooser loads, including Staff PIN for attendants, cashiers and managers. No employee credentials were used and no production transactions were created.

## Backend — current, no replay required

Supabase project `haeakygzrnrjwphmhlkp` remains the configured backend. All 14 migration filenames and SHA-256 values match the private production ledger. The comparison returned no pending, remote-only or changed migration files.

The active `tablet-login` function is version 2. Both deployed source files match the local files after normalising line endings. Its health endpoint returns HTTP 200 with `available: true` and contract `tablet-login-v1`. No migration or unchanged function was unnecessarily replayed.

## Validation

- Before release: all 70 Flutter tests passed; six focused tests passed after the final styling changes; static analysis reported no issues.
- Release configuration/signing tests: all four passed.
- Production web artifact scan found the expected public backend configuration and refreshed attendant, cashier and manager UI. No known configured server credential, `.env`, keystore or QA entrypoint was found.
- Evidence: `tmp/ui-release-web-build.log`, `tmp/ui-release-web-verification.json`, `tmp/ui-release-cloudflare-deploy.log`, `tmp/ui-release-live-web-verification.json`, `tmp/ui-release-backend-health.json`.
- Live screenshot: `docs/design/2026-10-26/implemented/live-release-login.jpg`.

## Android

- Signed universal APK: `Ajadico-release-live-backend-20261026-100003.apk` in the workspace and `C:/Users/NEWUSER/Downloads/`.
- Application ID `com.ajadico.energy`, version `1.0.3`, version code `4`, verified from packaged Android metadata.
- Architectures: arm64-v8a, armeabi-v7a and x86_64.
- Size: 65,639,715 bytes.
- SHA-256: `1665c783a4be8f2b2e29eb95519c1bf64ca472d5671f59a0bac2e27573e3ab0b`.
- Android signature verification passed. Certificate SHA-256 `352595663d3a78553d2259346373640396a55f3421e071f0f4ec4107bf3bfb32` matches the previous release signing identity.
- The APK contains the expected public backend configuration and refreshed attendant, cashier and manager UI. No known configured server credential, `.env`, signing file or preview fixture was found in the streamed artifact scan.
- The Downloads copy matches the verified artifact checksum.
- Evidence: `tmp/ui-release-android-build.log`, `tmp/ui-release-apk-verification.json`.

The signed APK is ready for distribution and installation. No app-store upload or physical-device installation was performed. Existing Android installations need this APK to receive the UI changes; the website updates independently.

## Web ZIP and requested Cloudflare republish

The user separately requested a bundled web version and deployment to Cloudflare. The existing release build was checked against source modification times, scanned again and packaged with files at the ZIP root, including `index.html`, `_headers` and `_redirects`.

- ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.3-20261026-100405.zip`.
- Contents: 35 production files; 14,332,744 bytes compressed.
- ZIP SHA-256: `79f9cd363969c829cd2d923f3f3510f23d6cc82133b9d85f1dd35cb84fd07382`.
- New Cloudflare production deployment: https://2ec3ef0d.ajadico-gas.pages.dev.
- Production address remains https://ajadico-gas.pages.dev.
- Cloudflare reused the matching uploaded assets and published the headers and redirects. No source rebuild was needed because production inputs predate the verified release build.
- Evidence: `tmp/ui-release-web-bundle.json`, `tmp/ui-web-bundle-cloudflare-deploy.log`, `tmp/ui-web-bundle-live-verification.json`.
