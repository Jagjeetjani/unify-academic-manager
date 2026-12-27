# CU Pulse — Clean-Room Academic Manager for Chandigarh University

A privacy-first, offline-first, zero-cost-to-launch **Flutter** academic manager for **Chandigarh University Mohali (`students.cuchd.in`)**.

## Architecture

- `packages/portal_engine` — Pure Dart headless portal adapter engine (`PortalAdapter` contract, serialized `OperationQueue` + `Pacer`, ASP.NET WebForms helpers, Ed25519-verifiable remote JSON bundle loader, CUIMS Mohali adapter, realistic `DemoPortalAdapter`, timetable- & holiday-aware `AttendancePredictor`, `GpaCalculator`, RFC 5545 `.ics` exporter).
- `packages/local_db` — Drift (SQLite) + SQLCipher-ready local encrypted storage covering every CUIMS module, snapshot diffing (`SnapshotDiffEngine` for delta alerts), offline planner tasks, and passphrase-encrypted `.cuabak` backup/restore (AES-256-GCM + PBKDF2).
- `apps/mobile` — Flutter Android + iOS app (`com.cupulse.academics`) using Riverpod, GoRouter, Material 3 (Light / Dark / AMOLED), `fl_chart`, PDF export, biometric lock, WorkManager background sync, local notifications, and a native Android timetable home widget.
- `config/cuims_bundle.json` — Remote-updatable portal header/selector/calendar/mess-menu bundle designed for $0/month static hosting on Cloudflare Pages or GitHub Pages/Raw.

## Security Defaults

- `android:usesCleartextTraffic="false"` (HTTPS only, system CA trust)
- Zero hardcoded API keys, encryption keys, or third-party ad SDKs
- Zero exported helper Activities
- Database encryption key & CUIMS credentials stored only inside device Keystore / Keychain (`flutter_secure_storage`)
- Read-only scraping by default — official CUIMS Leave/SWC forms open explicitly in Chrome Custom Tabs

## Development

```bash
# Run headless engine tests
cd packages/portal_engine && dart test

# Run local database & diff tests
cd packages/local_db && dart test

# Analyze, test, and build release APK
cd apps/mobile
flutter analyze
flutter test
flutter build apk --release --obfuscate --split-debug-info=build/symbols
```
