Current release: **1.0.6 (build 7)**. See [remaining-screen release](REMAINING_SCREENS_2026-10-27.md). The record below describes 1.0.5.

# Operational screen release - 27 October 2026

Version **1.0.5 (build 6)**.

## Published web

- Production: https://ajadico-gas.pages.dev/
- Immutable deployment: https://45c77e30.ajadico-gas.pages.dev/
- Both URLs report 1.0.5/build 6 and their main JavaScript matches the local build:
  `12e32c0aef51f8dfe29c47da07131a3f7a41dda81895fd753ab594f235b5df78`.
- Web ZIP: `C:\Users\NEWUSER\Downloads\Ajadico-web-v1.0.5-20261027-192620.zip`; 14,336,541 bytes, 35 compiled files.
- ZIP SHA-256: `323701329ee2b64fc1b4b54df469174cc044e34d8a6cb4dc34c8f7dcc1d80010`.
- Main entrypoint is `lib/main.dart`, with the existing public backend settings.
  Release scan found all six updated forms and existing role workspaces, no
  configured server credential, no credential file and no debug preview entrypoint.

## Changes

Existing tank-dip, fuel-delivery, station-expense, fuel-price, safe-cash-count and
closing-reading forms now share a pale station guide on desktop and expandable
help on mobile. Task headings and stock/approval explanations use simpler words.
Phone dip fields stack; measured versus calculated stock remains distinct.
Original fields, confirmations, evidence, save handlers, calculations, role
restrictions and navigation callbacks remain in the existing screens.
No migration, production test record or permission-model change was required.

## Verification

- Web release build passed and exact hosted bundles were compared by SHA-256.
- 21 smoke/control/cash/responsive tests passed in
  `tmp/supporting-screens-all-passing.log` before the final mobile field refinement.
- The final responsive suite passes at 320, 390 and 1280 pixels with entered dips,
  expandable help and scrolling: `tmp/supporting-screens-final-responsive-pass.log`.
- Static analysis found no issues: `tmp/supporting-screens-analysis-final.log`.
- All six screens captured on desktop and phone. Delivery validation and back
  navigation, live dip difference and mobile help were exercised in the browser.
  No live submission or photo upload was performed. See root `design-qa.md`.
- The framework's existing Cupertino-font and Android build-tool deprecation
  warnings are recorded in build logs; no toolchain upgrade was mixed into this UI change.

## Local preview

http://127.0.0.1:58746/?screen=forms opens the six real widgets with isolated
example data. This route belongs only to the debug test entrypoint and is not
part of the production app. Its data was not provisioned into the live database.

## Signed Android package

- APK: `C:\Users\NEWUSER\Downloads\Ajadico-release-live-backend-20261027-194127.apk`; 65,656,099 bytes.
- SHA-256: `0f87b9a923e637e83a1f9b061a06552b0e69bf8fd25e0cb09fc43418ae460beb`.
- Package `com.ajadico.energy`, versionName 1.0.5, versionCode 6; architectures
  arm64-v8a, armeabi-v7a and x86_64.
- Release signature verified. Certificate SHA-256 matches the prior release:
  `352595663d3a78553d2259346373640396a55f3421e071f0f4ec4107bf3bfb32`.
- Release scan confirms public backend configuration and all six screens, with no
  known configured server secret, credential file or debug preview entrypoint.
- Downloads copy matches the workspace artifact. No device installation or store
  upload was performed. Build evidence: `tmp/supporting-screens-android-release.log`;
  scan: `tmp/supporting-screens-apk-verification.json`.
