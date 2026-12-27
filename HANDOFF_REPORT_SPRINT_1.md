# CU Pulse — Sprint 1 Handoff Report

**Repository:** `C:\DRIVE_D\Collegia\cu_academic_manager`  
**Package / App ID:** `com.cupulse.academics`  
**Branch:** `master` (`HEAD` = `2e2278c`)  
**Date:** 2026-12-27

---

## 1. Git Commits & Verification Results

### Commit History
| Commit | Message | Scope |
| --- | --- | --- |
| `91c24ba` | `chore: initial baseline before sprint 1` | 135 files (`.gitignore` hardened to exclude `.gradle/`, `local.properties`, `debug_captures/`, `*.html`, `*.jks`, `key.properties`, `apps/mobile/build/symbols/`) |
| `ac898ce` | `feat: sprint 1 phase A - cleanup, host pinning, encryption, lock & isolation` | 15 files changed (`+526 / -128`) |
| `4c46a84` | `feat: sprint 1 phase B - cookies, resilient sync, IST notifications & backup restore` | 15 files changed (`+1418 / -155`) |
| `e48b073` | `feat: sprint 1 phase C - UX fixes, captcha reload, planner edit & widget tap` | 13 files changed (`+712 / -217`) |
| `2e2278c` | `feat: sprint 1 phase D - debug-only live CUIMS capture pipeline` | 7 files changed (`+704 / -170`) |

### Final Verification Results (`flutter pub get` + `flutter analyze` + `flutter test`)
| Package | `flutter analyze` | `flutter test` | Notes |
| --- | --- | --- | --- |
| `packages/portal_engine` | `No issues found!` (0 errors, 0 warnings, 0 infos) | **17 passed / 0 failed** | Covers WebForms, parsers, predictor, GPA, ICS time parsing, Ed25519 signature verification, FIFO queue, `LenientCookieJar` slash cookies + JSON serialize/hydrate + expiry/host/path scoping, host pinning, `RemoteBundleLoader.fetch`, Demo adapter |
| `packages/local_db` | `No issues found!` (0 errors, 0 warnings, 0 infos) | **4 passed / 0 failed** | Covers AES-256-GCM field cipher + tampering, `.cuabak` backup passphrase rejection, encrypted tasks/alerts + legacy plaintext fallback + `clearAccountData()`, full atomic `.cuabak` export -> wipe -> import round-trip |
| `apps/mobile` | `No issues found!` (0 errors, 0 warnings, 0 infos) | **2 passed / 0 failed** | Covers Onboarding minimal UI and authenticated Demo Dashboard |

### Additional Script & Build Checks
- `scripts/pull_debug_capture.ps1`: PowerShell parser syntax check passed (`PS1 syntax OK`).
- `git check-ignore debug_captures/ignore_check.tmp`: confirmed ignored (`debug_captures/` excluded from git).
- `flutter build apk --debug --target-platform android-x64`: **succeeded** (178.6s).
- **Remaining non-blocking build warning:** Gradle warns that `home_widget` (`0.7.0+1`) and `share_plus` (`10.1.4`) still apply the Kotlin Gradle Plugin (KGP) directly rather than Built-in Kotlin (pre-existing, harmless today on AGP 9.0.1 / Kotlin 2.3.20).
- **Dependency note:** `apps/mobile/pubspec.yaml` retains `dependency_overrides: image: 4.5.4` for `pdf 3.12.0` / `archive 4.0.9` / `xml 6.6.1` compatibility. `flutter pub get` reports newer major versions available across dependencies (not upgraded in Sprint 1 to preserve build stability).

---

## 2. Completed Changes Map

### Phase A — Git Safety Net, Cleanup & Security Hardening (`ac898ce`)
- [x] Git baseline initialized & `.gitignore` updated (`debug_captures/`, `*.html`, keystores, Gradle caches).
- [x] Broken example templates removed (`packages/portal_engine/example/portal_engine_example.dart`, `packages/local_db/example/local_db_example.dart` — deleted prior to `ac898ce` or in cleanup pass; confirmed absent).
- [x] Unused dependencies removed:
  - `packages/portal_engine/pubspec.yaml`: removed `cookie_jar`, `dio_cookie_manager`, `intl`.
  - `apps/mobile/pubspec.yaml`: removed `cupertino_icons`.
- [x] Fixed `unnecessary_library_name` lint in `packages/portal_engine/lib/portal_engine.dart` and `packages/local_db/lib/local_db.dart`.
- [x] Strict HTTPS host allowlist pinning (`students.cuchd.in` only):
  - `packages/portal_engine/lib/src/net/portal_transport.dart`
  - `packages/portal_engine/lib/src/adapters/cuims/cuims_mohali_adapter.dart`
  - `packages/portal_engine/test/portal_engine_test.dart` (verifies `http://`, `evil.example.com`, `phish.cuchd.in.evil.com`, `other.example.com` rejected)
- [x] Truthful `refreshRemoteBundle()` + Ed25519 signing hooks (`kPinnedBundlePublicKeyBase64`, `kPinnedBundleSignatureUrl`):
  - `packages/portal_engine/lib/src/config/remote_bundle_loader.dart` (`RemoteBundleFetchResult`, `fetch()`, `allowedBaseUrlHosts`)
  - `apps/mobile/lib/core/state/app_controller.dart`
- [x] AES-256-GCM encryption for `change_alerts` (`title`, `body`) and `planner_tasks` (`title`, `details`) with plaintext read fallback + `Isolate.run()` for PBKDF2/AES-GCM `.cuabak` backup crypto:
  - `packages/local_db/lib/src/crypto/field_cipher.dart`
  - `packages/local_db/lib/src/db/academic_database.dart`
  - `packages/local_db/test/local_db_test.dart`
- [x] Account isolation on `signOut()` (`clearAccountData()` clears `encrypted_snapshots`, `change_alerts`, `read_notices`; `wipeAll()` clears tasks and preferences too) + confirmation `AlertDialog`s:
  - `apps/mobile/lib/core/state/app_controller.dart`
  - `apps/mobile/lib/features/settings/settings_page.dart`
- [x] Biometric lock lifecycle hardening (15s pause grace window, no silent unlock on unexpected `local_auth` exceptions, device-support check with SnackBar):
  - `apps/mobile/lib/features/onboarding/biometric_lock_overlay.dart`
  - `apps/mobile/lib/features/shell/main_shell.dart`
  - `apps/mobile/lib/features/settings/settings_page.dart`

### Phase B — Sync Resilience, Cookie Persistence, Notifications & Backups (`4c46a84`)
- [x] `LenientCookieJar` JSON serialize/hydrate with host scoping, RFC 6265 path prefix matching, `Max-Age`/`Expires` pruning:
  - `packages/portal_engine/lib/src/net/portal_transport.dart`
  - `packages/portal_engine/test/portal_engine_test.dart`
- [x] Encrypted session cookie persistence (`cupulse_cuims_cookies_v1`) in `FlutterSecureStorage`, hydrated on `bootstrap()` / sync / background sync, cleared on `signOut()`:
  - `apps/mobile/lib/core/services/secure_credentials.dart`
  - `apps/mobile/lib/core/state/app_controller.dart`
  - `apps/mobile/lib/core/services/background_sync_service.dart` (also respects `prefs.remoteBundleUrl`, passes `previousSnapshot`, replaces empty catches with debug-gated `debugPrint`)
- [x] Step 2 invalid-UID detection (missing `#imgCaptcha` / password input or UID rejection copy -> `PortalErrorCode.invalidCredentials`):
  - `packages/portal_engine/lib/src/adapters/cuims/cuims_mohali_adapter.dart`
- [x] Partial-sync preservation + non-fatal `syncWarnings` + `(stage, completed, total)` progress callback + `AcademicSnapshot.fromJson`/`copyWith` (transient `syncWarnings` excluded from persisted JSON):
  - `packages/portal_engine/lib/src/models/academic_models.dart`
  - `packages/portal_engine/lib/src/core/portal_adapter.dart`
  - `packages/portal_engine/lib/src/adapters/cuims/cuims_mohali_adapter.dart`
  - `packages/portal_engine/lib/src/adapters/demo/demo_portal_adapter.dart`
- [x] Per-section refresh (`refreshAttendance`, `refreshTimetable`, `refreshMarksAndResults`) with 60-second manual cooldown per scope:
  - `apps/mobile/lib/core/state/app_controller.dart`
- [x] Native Kotlin timezone `MethodChannel('com.cupulse.academics/system')` returning `TimeZone.getDefault().id` (fallback `'Asia/Kolkata'`) + `tz.setLocalLocation()` + Android 13+ `POST_NOTIFICATIONS` permission request + collision-free deterministic FNV-1a task notification IDs (with `pendingNotificationRequests()` collision probing and cancellation on delete/complete) + uncapped weekly timetable reminders:
  - `apps/mobile/android/app/src/main/kotlin/com/cupulse/academics/MainActivity.kt`
  - `apps/mobile/lib/core/services/notification_service.dart`
  - `apps/mobile/lib/core/services/widget_sync_service.dart` (debug-gated logging)
- [x] Atomic `.cuabak` export & restore (`snapshot`, `read_notices`, `change_alerts`, `tasks`, `preferences` inside `BEGIN IMMEDIATE` / `COMMIT` / `ROLLBACK` transaction; crypto performed prior to transaction) + real temp `.cuabak` file share via `Share.shareXFiles` + Restore Backup paste/passphrase dialog + inline `https://` URL validation + `StatefulWidget` dialogs:
  - `packages/local_db/lib/src/db/academic_database.dart`
  - `packages/local_db/test/local_db_test.dart`
  - `apps/mobile/lib/features/settings/settings_page.dart`
  - **Architectural note:** Restore Backup uses paste-payload + passphrase (no `file_picker` plugin added) to avoid the previously observed AGP 9.0.1 / `compileSdk` AAR conflict.

### Phase C — UI/UX Polish & Audit Bug Fixes (`e48b073`)
- [x] Live sync progress bar + stage label (`"Syncing attendance (2/11)..."`) + dismissible error / partial-sync warning banners:
  - `apps/mobile/lib/features/shell/main_shell.dart`
- [x] Compact `"Demo Mode · Sign in to CUIMS"` bar on `DashboardPage` + router update allowing `/login` while in Demo Mode (preserving Back navigation):
  - `apps/mobile/lib/features/dashboard/dashboard_page.dart`
  - `apps/mobile/lib/app/router.dart`
- [x] One-line independent-tool disclaimer on `OnboardingPage` and `SettingsPage`.
  - `apps/mobile/lib/features/onboarding/onboarding_page.dart`
  - `apps/mobile/lib/features/settings/settings_page.dart` (added in `4c46a84`)
- [x] `DialogCaptchaSolver` converted to `StatefulWidget` (`_CaptchaDialog`) with `SingleChildScrollView`, in-place **Reload CAPTCHA** button (`onReload` callback in `CaptchaChallenge`), and safe controller disposal:
  - `apps/mobile/lib/core/widgets/shared_widgets.dart`
  - `packages/portal_engine/lib/src/core/portal_adapter.dart`
- [x] `AttendancePage`: subject mute/unhide icon button calling `toggleHideSubject()`, pull-to-refresh calls `refreshAttendance()`:
  - `apps/mobile/lib/features/attendance/attendance_page.dart`
- [x] `PlannerPage`: shows saved `details` notes, tap/edit button for existing tasks, `StatefulWidget` bottom sheet disposing controllers, inline empty-title validation, local-timezone reminder scheduling:
  - `apps/mobile/lib/features/planner/planner_page.dart`
- [x] `FeesPage`: `Expanded` + `FittedBox(fit: BoxFit.scaleDown)` on 3-column summary row:
  - `apps/mobile/lib/features/campus/campus_pages.dart`
- [x] `DashboardPage`: `Today` horizontal strip switched from fixed `height: 92` to `SingleChildScrollView` + `IntrinsicHeight` for 1.3× font scale safety:
  - `apps/mobile/lib/features/dashboard/dashboard_page.dart`
- [x] `DateSheetPage` date-only `DateTime(y, m, d)` days-left calculation + `IcsExporter.parseExamTimeSlot()` parsing 12h/24h ranges with `09:30–11:00` fallback (+ unit test):
  - `apps/mobile/lib/features/campus/campus_pages.dart`
  - `packages/portal_engine/lib/src/domain/ics_exporter.dart`
  - `packages/portal_engine/test/portal_engine_test.dart`
- [x] `ProfileIdCardPage`: `_StudentAvatar` renders `photoBase64` or HTTPS `photoUrl` with initials avatar fallback:
  - `apps/mobile/lib/features/campus/campus_pages.dart`
- [x] `CuPulseTimetableWidget`: tap-to-open `PendingIntent` launching `MainActivity` on `widget_root`, `widget_empty`, and `setPendingIntentTemplate` + `setOnClickFillInIntent` on `item_root`:
  - `apps/mobile/android/app/src/main/kotlin/com/cupulse/academics/widget/CuPulseTimetableWidget.kt`
  - `apps/mobile/android/app/src/main/res/layout/widget_timetable.xml`
  - `apps/mobile/android/app/src/main/res/layout/widget_timetable_item.xml`
- [x] Verified zero remaining empty `catch (_) {}` blocks across `apps/mobile/lib`, `packages/portal_engine/lib`, and `packages/local_db/lib`.

### Phase D — Debug-Only Live CUIMS Capture Pipeline (`2e2278c`)
- [x] Pure-Dart `CuimsDebugCaptureSink` interface added to `portal_engine`, wired optionally into `CuimsMohaliAdapter` (captures `step1_login.html`, `step2_password.html`, `step3_home.html`, `captcha_*.png` including reloads, `profile.html`, `attendance.html`, `attendance_full.html`, `timetable.html`, `marks.html`, `results.html`, `datesheet.html`, `courses.html`, `fees.html`, `fees_receipts.html`, `hostel.html`, `leaves_duty.html`, `leaves_medical.html`, `leaves_general.html`, `notices.html`, `moocs.html`, plus `summary.json` with HTTP status, final URL, byte length, `parsedCount`, warnings, and `captchaSucceeded`).
  - `packages/portal_engine/lib/src/core/portal_adapter.dart`
  - `packages/portal_engine/lib/src/adapters/cuims/cuims_mohali_adapter.dart`
- [x] `DebugCaptureService` strictly gated by `if (!kDebugMode) return;` writing into Android app cache (`<cache>/cuims_debug_capture/`); writes `summary.json` atomically; **never stores passwords or cookies**.
  - `apps/mobile/lib/core/services/debug_capture_service.dart`
- [x] `DEBUG ONLY` **"Capture Debug Diagnostics"** toggle (default ON in debug builds, hidden and disabled in profile/release) on `LoginPage` and `SettingsPage`:
  - `apps/mobile/lib/core/state/app_controller.dart`
  - `apps/mobile/lib/features/onboarding/login_page.dart`
  - `apps/mobile/lib/features/settings/settings_page.dart`
- [x] Binary-safe pull script created: `scripts/pull_debug_capture.ps1` (uses `cmd.exe /c` + `adb exec-out run-as com.cupulse.academics tar -cf - -C cache/cuims_debug_capture . > <temp.tar>`, extracts with `tar.exe`, validates PNG magic bytes).

---

## 3. Known Risks or Deferred Items

1. **Live CUIMS Step 3 & Post-Login Parsers (Sprint 2 target):** Only Step 1 -> Step 2 -> `GenerateCaptcha.aspx` have been tested against live `students.cuchd.in`. Real DOM selectors, ASP.NET grid IDs, `comprehensive_stud_report.aspx` format (`fetchFullAttendanceReport()` currently returns `[]`), leaves pages, hostel HTML, and `notices` extraction require the live HTML captured in Phase D.
2. **CAPTCHA Reload Query Behavior:** `onReload` re-fetches the Step 2 `imgSrc` URL directly (preserving any server-side query parameter token). If `students.cuchd.in` requires a cache-buster or regenerates a token via ViewState postback on reload, Sprint 2 should adjust after checking the captured reload PNGs.
3. **CAPTCHA OCR & Signed Bundle Hosting (Deferred to Sprint 2+):** `kPinnedBundlePublicKeyBase64` and `kPinnedBundleSignatureUrl` in `app_controller.dart` are intentionally empty until Cloudflare Pages hosting and Ed25519 key provisioning are set up.
4. **Restore Backup File Picker:** Uses paste-payload + passphrase instead of native file picker to avoid the `file_picker` AAR metadata conflict under AGP 9.0.1. A lightweight native Android `ACTION_OPEN_DOCUMENT` `MethodChannel` can be added in Sprint 2 if desired.
5. **Pre-existing Release APK Stale:** `apps/mobile/build/app/outputs/flutter-apk/app-release.apk` (from pre-Sprint-1) was not rebuilt during Sprint 1; only the debug APK (`app-debug.apk`, `android-x64`) was rebuilt and launched on the emulator.
6. **Stale Manual Bundle Copy:** `config/cuims_bundle.json` and `apps/mobile/assets/cuims_bundle.json` remain two manual copies; keep in sync when updating selectors in Sprint 2.
7. **KGP Plugin Warnings:** `home_widget` and `share_plus` emit a future-Flutter warning regarding Built-in Kotlin migration.
8. **Unit Test Coverage Gaps:** `CuimsMohaliAdapter.login()` Step 2 invalid-UID detection and `fetchFullSnapshot()` partial-sync preservation do not yet have mock-Dio unit tests; adding mocked HTML fixture tests alongside real Sprint 2 HTML captures is recommended.

---

## 4. Emulator Status & Next Action for User

### Emulator Status
- **Device:** `Pixel_9` (`emulator-5554`, API 35, `x86_64`) — online and running.
- **Installed Build:** Fresh Sprint 1 Phase D **debug APK** (`com.cupulse.academics`).
- **Launch State:** App data on the emulator was cleared (`pm clear`) to remove a pre-Sprint-1 empty cached snapshot so the app opens cleanly on the Onboarding screen. No Flutter or AndroidRuntime exceptions in `logcat`.
- **Android 13+ Notification Permission:** Confirmed the OS notification prompt fires properly when a session exists.

### Next Action (1 Live CUIMS Login)
1. On the **Pixel_9 emulator**, tap **Sign in** on the Onboarding screen.
2. Enter your CUIMS **UID** and **Password**.
3. Confirm **"Capture Debug Diagnostics"** (`DEBUG ONLY • saves HTML & CAPTCHA (never passwords)`) is toggled **ON** (it defaults ON in debug builds).
4. Tap **Sign in**, solve the CAPTCHA dialog (you can also test the new **Reload CAPTCHA** button if desired), and let the sync run to completion (even if some sections show partial-sync warnings — all raw HTML responses and `summary.json` are still saved!).
5. Afterward, run this command from PowerShell to binary-safely pull everything into the git-ignored `debug_captures/` folder:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\DRIVE_D\Collegia\cu_academic_manager\scripts\pull_debug_capture.ps1" -Device emulator-5554
```

6. Verify the output shows valid `[PNG magic OK: True]` for every `captcha_*.png` and review `debug_captures\summary.json` (confirm no personal password appears anywhere). Share the `summary.json` and sanitized HTML structure (or pass `debug_captures/` locally) to start **Sprint 2 (live parser verification + CAPTCHA OCR)**.
