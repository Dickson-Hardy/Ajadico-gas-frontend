# PWA installation — 29 October 2026

The production web release already included the cash visibility fix at version 1.0.10+11. This web-only release is 1.0.11+12 and adds proper installation metadata and an install entry point. The existing native Android release remains 1.0.10+11.

## Cause and fix

The manifest had no app icons. Chrome requires actual 192px and 512px icons for its install promotion. The new manifest has a stable root ID/start URL/scope, standalone display, opaque PNG icons using the existing code-drawn Ajadico emblem, and a maskable safe area. Safari also has a 180px touch icon and home-screen metadata.

Install app is available on the web sign-in screen. It invokes the captured browser install prompt directly from a user gesture. When the browser cannot offer a prompt, it opens accessible installation instructions rather than pretending installation succeeded. Already-running standalone apps show that they are installed. No browser storage or offline cash data is cleared.

On Android Chrome: open https://ajadico-gas.pages.dev/, refresh, and tap Install app. Alternatively choose the browser menu, Install app or Add to Home screen, then confirm Install. Installation inside the chat's embedded browser is not supported; open the production URL in Chrome.

## Caching and service workers

Manifest and install-helper responses revalidate to avoid stale installation metadata. This change does not add API caching or register Flutter's deprecated service worker. Modern Chrome's install promotion does not require a service worker. Existing station data and offline queues keep their current storage behavior.

Official references: https://github.com/GoogleChrome/web.dev/blob/main/src/site/content/en/progressive-web-apps/install-criteria/index.md and https://docs.flutter.dev/platform-integration/web/faq#how-do-i-configure-a-service-worker

## Validation

Six Node tests cover native prompt capture/consumption, browser fallback, standalone behavior, failed prompts, installed events, and real PNG dimensions. Nine Flutter login/workspace tests passed. Static analysis: no issues. The native icon export renders the existing Ajadico custom painter, preserving the established brand.

Browser plugin unavailable; CUA browser controls/Playwright validate the built web login-to-install-help flow. Native installation on the user's Android device cannot be performed from the embedded test browser. Deployment and artifact checks are recorded in `tmp/pwa-release-manifest.json` after publishing.

## Published release

- Production: https://ajadico-gas.pages.dev/
- Immutable deployment: https://32e4d498.ajadico-gas.pages.dev/
- Version: 1.0.11+12, web-only.
- Main JavaScript SHA256: `e54a1c409e3397c10913850d8e7ee7acf22167fdfb892aefc550ebbf9e017e1f`, verified on both URLs.
- Manifest, install helper and all PNGs match local hashes on both URLs. Icon content types and dimensions verified.
- Live mobile sign-in shows Install app; its guide opens/closes without browser errors. Real Android OS installation was not performed from the embedded test browser.
- ZIP: `C:/Users/NEWUSER/Downloads/Ajadico-web-v1.0.11-20261029-113512.zip`, SHA256 `88e45e9e18c5dd3b07c1e59979c07202a94e9bb781b6251cf497c1d4d2e56604`.
- Screenshot: `C:/Users/NEWUSER/.codex/visualizations/2026/10/29/pwa-install/live-install-button.png`.
