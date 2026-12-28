# CU Pulse — Clean-Room Academic Manager for Chandigarh University

A privacy-first, offline-first, zero-cost-to-launch **Flutter** academic manager for **Chandigarh University Mohali (`students.cuchd.in`)**.

## Architecture

- `packages/portal_engine` — Pure Dart headless portal adapter engine (`PortalAdapter` contract, `CuimsBrowserTransport` interface, sliding-window `AspxPageRateLimiter` + serialized `OperationQueue`, ASP.NET WebForms/UpdatePanel Delta helpers, Ed25519-verifiable remote JSON bundle loader, CUIMS Mohali adapter with verified JSON WebMethods & SSR parsers, pure-Dart Offline Hybrid CAPTCHA OCR, realistic `DemoPortalAdapter`, timetable- & holiday-aware `AttendancePredictor`, `GpaCalculator`, RFC 5545 `.ics` exporter).
- `packages/local_db` — `sqlite3` + AES-256-GCM `FieldCipher` encrypted local storage (zero plaintext snapshots, alerts, or tasks), `SnapshotDiffEngine` for delta alerts, offline planner tasks, and isolate-backed passphrase-encrypted `.cuabak` backup/restore (PBKDF2-HMAC-SHA256 + AES-256-GCM).
- `apps/mobile` — Flutter Android + iOS app (`com.cupulse.academics`) using Riverpod, GoRouter, Material 3 (Light / Dark / AMOLED), `fl_chart`, PDF export, biometric lock, WorkManager background sync, local notifications, native Android headless Chromium `WebView` bridge (`CuimsWebViewBridge.kt`), custom adaptive vector icon, and a native Android timetable home widget.
- `config/cuims_bundle.json` — Remote-updatable portal header/selector/pacing/calendar/mess-menu bundle kept byte-identical with `apps/mobile/assets/cuims_bundle.json` (verified by `Bundle Sync Guard` test).

## Security & Reliability Defaults

- `android:usesCleartextTraffic="false"` (HTTPS only, system CA trust, strict `students.cuchd.in` host pinning, zero SSL error bypasses)
- Zero hardcoded API keys, encryption keys, or third-party ad SDKs; trackers/analytics blocked inside the WebView bridge
- Database DEK, credentials, and session cookies stored strictly inside Android Keystore / iOS Keychain (`flutter_secure_storage`)
- Online-CBT auto-login query tokens strictly scrubbed from Date Sheet entries
- Sliding-window `.aspx` rate guard (`4,200 ms` + jitter, max `2` hits per `9,500 ms` across GETs and UpdatePanel postbacks) + single-shot silent OCR session renewal
- Read-only scraping by default — official CUIMS Leave/SWC forms open explicitly in the external browser

## Development

```bash
# Run headless engine tests
cd packages/portal_engine && flutter test

# Run local database & diff tests
cd packages/local_db && flutter test

# Analyze, test, and run debug build on emulator/device
cd apps/mobile
flutter analyze
flutter test
flutter run
```
