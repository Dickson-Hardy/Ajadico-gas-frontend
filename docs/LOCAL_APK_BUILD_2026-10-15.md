# Local test APK — 15 October 2026

Status: built successfully and copied to Downloads. This is a debug-signed,
live-backend test artifact, not a production release or go-live approval.

## Artifact

- Filename: `Ajadico-local-test-debug-live-backend-20261015-122605.apk`.
- Copies: project root and `C:/Users/NEWUSER/Downloads/`.
- Size: 154918930 bytes (approximately 155 MB, 147.7 MiB).
- SHA-256: `3128b969faf2e49fcbd7dea143db3d4f20c2099df4183a2038e1e875be19cc1a`.
- Application ID: `com.ajadico.energy`.
- Display label: Ajadico Energy.
- Version: 1.0.0, version code 1; no release-version bump was made.
- Minimum Android API: 24. Target/compile API: 36.
- Architectures: arm64-v8a, armeabi-v7a and x86_64.
- Debuggable: yes, intentionally for the user-approved local test.
- Gradle result: BUILD SUCCESSFUL, 186 actionable tasks, 70 executed and 116
  up-to-date in the final invocation.
- No connected Android device was detected. No device installation or runtime
  acceptance test was performed.

## Backend and credential checks

The build embeds the approved gasstation Supabase HTTPS endpoint and its public
client key. The expected URL and public key were found in the finished APK.

No .env files were bundled. A streamed APK scan did not find the known server
credential values from the local configuration. This is a specific byte/content
check, not an exhaustive security audit or proof of secure backend permissions.

A read-only request to the live Auth settings endpoint returned HTTP 200. No
business records, accounts, roles or Auth mappings were changed by this build.
The database and server functions remain hosted remotely; the APK does not
contain the backend database/server or work as a standalone offline Auth service.

## Signature

Android apksigner verification passed.

- Certificate subject: C=US, O=Android, CN=Android Debug.
- Certificate SHA-256:
  `75eb904c9d39348f8d3f533b0ce78c60731b2ffde54baa89caa6c4e742aaca62`.
- This matches the older Downloads/ajadico-v1.0.0-live.apk certificate.
- No production keystore was supplied or created, and the production release
  signing guard was not disabled.
- Certificate equality does not replace an actual upgrade/data-preservation test.
  Do not uninstall the old app merely to force an update.

## Toolchain restored

- Flutter 3.44.4 / Dart 3.12.2, using the existing cached SDK.
- Microsoft OpenJDK 21.
- Android SDK at `C:/Users/NEWUSER/AppData/Local/Android/Sdk`.
- Android platforms 35 and 36; build tools 35.0.0 and 36.0.0.
- Android NDK 28.2.13676358 and CMake 3.22.1.
- Gradle 8.14; existing AGP/Kotlin project versions retained.
- Android SDK licences were accepted by the user in their separate PowerShell
  window, not automatically accepted by the build helper.

The final Pub/Gradle invocation used offline flags. Restoring missing SDK and
Maven artifacts beforehand required internet access. This was not a completely
air-gapped setup.

Google SDK archive checksums were checked against Google repository metadata.
Flutter native jars were fetched from Google's official Flutter Maven storage
and compared to its x-goog-hash MD5 metadata over HTTPS. Those integrity checks
are distinct from the final APK signing verification.

## Rebuild

The helper reads only explicitly whitelisted public values from .env or the
process environment. It does not dot-source .env or export its service-role key.

```powershell
./scripts/build_android_local.ps1 `
  -FlutterSdkPath 'C:/Users/NEWUSER/Documents/Codex/2026-06-30/so/work/tools/flutter_sdk_extract/flutter' `
  -AndroidSdkPath 'C:/Users/NEWUSER/AppData/Local/Android/Sdk' `
  -Mode Debug -Offline `
  -InitScriptPath 'C:/Users/NEWUSER/AppData/Local/ajadico-build-tools/flutter-verified-cache.init.gradle'
```

The per-build init script supplies exact verified Flutter artifacts from a local
Maven cache. It is scoped to this app, excludes Flutter's included Gradle build,
and does not change global Gradle repositories. Preserve that cache for offline
rebuilds. The offline helper limits parallel workers and uses a bounded Gradle heap.

Android local.properties now points to the restored SDK and cached Flutter SDK;
this is ignored machine-local configuration.

Resolving with cached Flutter 3.44.4 updated pubspec.lock to that SDK's compatible
dependency pins (10 package version changes). This is a build compatibility
resolution, not a deliberate dependency upgrade. Review the lockfile difference
before selecting a production toolchain; pubspec.yaml was not changed.

## Checks and limitations

- Dart analysis: no issues found.
- Named-pump checks: 22 passed.
- Shift-adjustment arithmetic/serialization checks: 8 passed.
- Release-configuration Python tests: 4 passed.
- Build helper syntax parsing passed.
- APK signature, manifest/package metadata, backend configuration and known-secret
  scans passed. The Downloads copy has the same SHA-256 as the inspected artifact.
- Native/widget and real-phone acceptance were not performed in this build.
- Compiler/build warnings remain about Kotlin/plugin compatibility, older Java
  source/target level, SDK XML versions and future Gradle compatibility. No
  unrelated toolchain migration or warning suppression was applied.
- Current Android manifest permits cleartext traffic; this debug build is not
  a production-security certification.
- Verified management account linking, staff tablet enrollment, legacy API/storage
  hardening and complete financial/device acceptance remain outstanding.
- Actions taken in this APK can affect the live backend. Use controlled testing;
  do not create dummy business transactions in production to demonstrate screens.

Approximately 1.51 GB of this task's redundant temporary download chunks/partial
archives were removed to recover build space. They are re-downloadable; verified
SDK archives and installed SDK tools were retained. Existing APKs and business
data were not deleted.
