# PROJECT_STATUS_REPORT — CU Pulse (Academic Manager)

**Audit Type:** Full read-only architecture, code quality, security, and public-launch readiness audit  
**Repository Root:** `C:\DRIVE_D\Collegia\cu_academic_manager`  
**Audit Date:** 2026-12-27  
**Audited Codebase:** 31 Dart files (`apps/mobile`, `packages/portal_engine`, `packages/local_db`) + 2 Kotlin files + 2 test files + config/manifest assets (~6,800 LOC total)

> **Scope & Honesty Note:** Every finding below is verified directly against the current files in the workspace. No application source files were created, edited, or deleted. No API keys, credentials, or secrets exist in this repository (and none are printed).

---

## 1. EXECUTIVE SUMMARY & TECH STACK

### What the App Currently Does
**CU Pulse** is a clean-room, offline-first, privacy-first **Flutter** academic manager built for **Chandigarh University Mohali (`https://students.cuchd.in`)** with zero backend servers and zero ad SDKs. Students can either explore a realistic offline **Demo Mode** or sign in directly to CUIMS over HTTPS (two-step ASP.NET WebForms login + CAPTCHA dialog) to cache attendance, timetable, marks, results, date sheet, courses, fee statements, hostel details, leaves, notices, and MOOC coordinators inside an encrypted local SQLite snapshot. It adds value on top of the portal with a holiday- and timetable-aware bunk/recovery predictor, a What-If SGPA/CGPA studio, PDF/ICS exports, an offline homework/reminder planner, a native Android timetable home widget, and biometric app lock. **Current maturity:** polished MVP prototype — **Demo Mode works end-to-end**, **live CUIMS Step 1 → Step 2 → CAPTCHA PNG download is verified**, but **live post-login scraping, background sync cookie persistence, backup restore, production signing, and iOS plugin setup still have launch-blocking gaps.**

### Complete Tech Stack

| Layer | Technology / Library | Notes (Verified from `pubspec.yaml` & Gradle/iOS files) |
|---|---|---|
| **Mobile Framework** | **Flutter** (`Dart ^3.8.0`, installed `Flutter 3.44.1 / Dart 3.12.1`) | Android + iOS project scaffolded; **only Android has been built/tested** |
| **UI & Styling** | Material 3 (`useMaterial3: true`), custom `CuPalette` / `CuTheme` | 4 modes: System, Light, Dark, AMOLED (`apps/mobile/lib/app/theme.dart`) |
| **State Management** | `flutter_riverpod ^2.6.1` (`StateNotifierProvider`) | Single global `AppController` / `AppState` (`app_controller.dart`) |
| **Navigation / Routing** | `go_router ^14.8.1` (`StatefulShellRoute.indexedStack`) | 5-tab shell + 11 pushed routes + 2 auth routes (`app/router.dart`) |
| **Backend / API** | **None (Direct client-to-portal scraping)** | `dio ^5.8.0+1` + custom `LenientCookieJar` talking straight to `students.cuchd.in` |
| **Remote Config** | Static HTTPS JSON (`RemoteBundleLoader`) | Designed for Cloudflare Pages / GitHub Raw (`config/cuims_bundle.json`); **not yet hosted** |
| **Local Database** | `sqlite3 ^2.7.5` + `sqlite3_flutter_libs ^0.5.32` | Single DB file `cu_pulse_v1.db` (WAL mode); **only `encrypted_snapshots` column is AES-256-GCM encrypted** (NOT SQLCipher) |
| **Crypto & Secure Storage** | `cryptography ^2.7.0` (AES-256-GCM, PBKDF2-HMAC-SHA256, Ed25519) + `flutter_secure_storage ^9.2.4` | Random 256-bit DB DEK + optional CUIMS credentials in Android Keystore / iOS Keychain |
| **Auth / App Lock** | `local_auth ^2.3.0` + `FlutterFragmentActivity` | Device biometrics/PIN gate; **cold start only** (not on resume) |
| **Charts / Media / Docs** | `fl_chart ^0.70.2`, `pdf ^3.11.3`, `printing ^5.14.2`, `qr_flutter ^4.1.0`, `share_plus ^10.1.4`, `url_launcher ^6.3.1`, `intl ^0.20.2` | `dependency_overrides: image: 4.5.4` required to avoid `archive 4.0.9` / `image 4.11` crash |
| **HTML Parsing** | `html ^0.15.5` + `WebFormsHelper` | CSS selector-driven via `PortalBundle` |
| **Background & Alerts** | `workmanager ^0.10.0`, `flutter_local_notifications ^19.0.0`, `timezone ^0.10.0` | `coreLibraryDesugaring` (`desugar_jdk_libs:2.1.5`) enabled in Android |
| **Home Screen Widget** | `home_widget ^0.7.0+1` + native Kotlin `CuPulseTimetableWidget.kt` | Android only; **no iOS WidgetKit extension** |
| **Native Build Tooling** | Android AGP `9.0.1`, Gradle `9.1.0`, Kotlin `2.3.20`, `minSdk = 26`, `compileSdk/targetSdk = flutter.*` | ProGuard/R8 + resource shrinking enabled in release; **KGP warnings** on `home_widget` & `share_plus` |
| **Unused Dependencies** | `cookie_jar`, `dio_cookie_manager`, `intl` (in `packages/portal_engine`); `cupertino_icons` (in `apps/mobile`) | Zero imports found in source or tests |
| **Hosting / Deployment / CI** | **None configured** | No `.git` repo, no GitHub Actions/CI, no Vercel/Firebase/Supabase/CDN config files |

### Environment Variables & Missing Config Files
- **Runtime environment variables required:** **None** (the app reads no `.env` files, `String.fromEnvironment`, or API keys).
- **Missing config files / external artifacts required before public launch:**
  1. `apps/mobile/android/key.properties` + production release upload keystore (`.jks`) — currently `signingConfig = signingConfigs.getByName("debug")` in `apps/mobile/android/app/build.gradle.kts:29`.
  2. Hosted remote bundle JSON + Ed25519 detached signature file (`.sig`) + pinned Ed25519 public key (no URL or public key is configured yet).
  3. **Git repository** (`.git` does not exist) and CI workflow (tests, analyze, signed release build, bundle sync check).
  4. **App Store / Play Store legal & branding files:** privacy policy URL, terms of service URL, custom launcher icons (currently default Flutter icons), Android widget preview layout/image.
  5. **iOS `Info.plist` keys missing:** `NSFaceIDUsageDescription`, `LSApplicationQueriesSchemes` (`tel`, `mailto`), `BGTaskSchedulerPermittedIdentifiers` / `UIBackgroundModes`.
  6. **Crash reporting / observability config:** none (no Crashlytics, Sentry, or PostHog).

---

## 2. ARCHITECTURE & FILE STRUCTURE

### Core Source Tree (excluding build outputs, `.dart_tool`, `.gradle`, `.idea`, boilerplate)

```text
cu_academic_manager/
├── .gitignore
├── README.md
├── config/
│   └── cuims_bundle.json                           # Canonical selector/header/holiday/mess JSON (duplicated in assets/)
├── packages/
│   ├── portal_engine/                              # Pure Dart headless portal engine
│   │   ├── pubspec.yaml
│   │   ├── lib/
│   │   │   ├── portal_engine.dart                  # Barrel export
│   │   │   └── src/
│   │   │       ├── core/
│   │   │       │   ├── portal_adapter.dart         # PortalAdapter interface, CaptchaSolver, PortalRegistry
│   │   │       │   ├── portal_bundle.dart          # PortalBundle, AcademicCalendarConfig, built-in fallback
│   │   │       │   ├── portal_capabilities.dart    # Feature capability flags
│   │   │       │   └── portal_result.dart          # Sealed PortalResult<T>, PortalErrorCode
│   │   │       ├── models/
│   │   │       │   └── academic_models.dart        # 14 immutable JSON-serializable domain models (850 LOC)
│   │   │       ├── net/
│   │   │       │   ├── operation_queue.dart        # Strictly serialized FIFO queue for WebForms
│   │   │       │   ├── pacer.dart                  # Rate limiter with jitter
│   │   │       │   └── portal_transport.dart       # HTTPS-only Dio + LenientCookieJar + manual redirects
│   │   │       ├── webforms/
│   │   │       │   └── webforms_helper.dart        # __VIEWSTATE / postback / table / select extraction
│   │   │       ├── config/
│   │   │       │   └── remote_bundle_loader.dart   # HTTPS fetch + optional Ed25519 verification
│   │   │       ├── adapters/
│   │   │       │   ├── cuims/
│   │   │       │   │   ├── cuims_mohali_adapter.dart
│   │   │       │   │   └── cuims_parsers.dart
│   │   │       │   └── demo/
│   │   │       │       └── demo_portal_adapter.dart
│   │   │       └── domain/
│   │   │           ├── attendance_predictor.dart   # Bunk/recovery math + holiday/timetable forecasting
│   │   │           ├── gpa_calculator.dart         # CU 10-point scale + SGPA/CGPA projection
│   │   │           └── ics_exporter.dart           # RFC 5545 .ics export for timetable & exams
│   │   ├── example/portal_engine_example.dart      # [BROKEN TEMPLATE BOILERPLATE]
│   │   └── test/portal_engine_test.dart            # 14 unit tests
│   └── local_db/                                   # Encrypted SQLite persistence package
│       ├── pubspec.yaml
│       ├── lib/
│       │   ├── local_db.dart
│       │   └── src/
│       │       ├── crypto/field_cipher.dart        # AES-256-GCM + PBKDF2-HMAC-SHA256 .cuabak cipher
│       │       ├── db/academic_database.dart       # SQLite schema v1, CRUD, backup export/import
│       │       ├── diff/snapshot_diff_engine.dart  # Computes ChangeAlert deltas between snapshots
│       │       └── models/planner_models.dart      # PlannerTask, ChangeAlert, AppPreferences
│       ├── example/local_db_example.dart           # [BROKEN TEMPLATE BOILERPLATE]
│       └── test/local_db_test.dart                 # 3 unit tests
└── apps/mobile/                                    # Flutter app (`com.cupulse.academics`)
    ├── pubspec.yaml
    ├── assets/cuims_bundle.json                    # Exact copy of config/cuims_bundle.json
    ├── test/widget_test.dart                       # 2 widget tests
    ├── android/app/
    │   ├── build.gradle.kts                        # minSdk 26, R8 minify, desugaring, debug release signing
    │   ├── proguard-rules.pro
    │   └── src/main/
    │       ├── AndroidManifest.xml                 # Hardened: usesCleartextTraffic=false, allowBackup=false
    │       ├── res/xml/network_security_config.xml # System CA only, cleartext forbidden
    │       ├── res/xml/widget_timetable_info.xml
    │       ├── res/layout/widget_timetable*.xml
    │       ├── res/drawable/widget_bg.xml
    │       └── kotlin/com/cupulse/academics/
    │           ├── MainActivity.kt                 # FlutterFragmentActivity
    │           └── widget/CuPulseTimetableWidget.kt
    ├── ios/Runner/Info.plist                       # Default scaffold ("Cu Pulse", missing plugin keys)
    └── lib/
        ├── main.dart                               # ProviderScope + CuPulseApp + cold-start bootstrap()
        ├── app/
        │   ├── router.dart                         # GoRouter routes + auth redirect
        │   └── theme.dart                          # Material 3 Light/Dark/AMOLED themes
        ├── core/
        │   ├── services/
        │   │   ├── background_sync_service.dart    # WorkManager periodic task dispatcher
        │   │   ├── notification_service.dart       # Local delta & class/task reminders
        │   │   ├── pdf_export_service.dart         # Attendance report & fee receipt PDFs
        │   │   ├── secure_credentials.dart         # Keystore/Keychain wrapper
        │   │   └── widget_sync_service.dart        # HomeWidgetPreferences JSON bridge
        │   ├── state/app_controller.dart           # Global StateNotifier<AppState> (411 LOC)
        │   └── widgets/shared_widgets.dart         # SurfaceCard, MetricRing, StatusPill, DialogCaptchaSolver
        └── features/
            ├── onboarding/                         # onboarding_page, login_page, biometric_lock_overlay
            ├── shell/main_shell.dart               # Bottom NavigationBar + top sync bar + lock gate
            ├── dashboard/dashboard_page.dart
            ├── attendance/                         # attendance_page, subject_detail_page
            ├── predictor/predictor_page.dart
            ├── timetable/timetable_page.dart
            ├── academics/academics_page.dart       # Marks + Results & What-If GPA Studio
            ├── campus/                             # more_hub_page, campus_pages.dart (8 pages in 1 file, 739 LOC)
            ├── planner/planner_page.dart
            └── settings/settings_page.dart
```

### High-Level Data Flow
1. **Bootstrap (`main.dart` → `AppController.bootstrap()`):**
   - Loads bundled `assets/cuims_bundle.json`, opens `cu_pulse_v1.db` using a random 256-bit key fetched/created via `SecureCredentialsStore`.
   - Optionally fetches `prefs.remoteBundleUrl` via `RemoteBundleLoader` (currently unsigned).
   - Decrypts cached `AcademicSnapshot` for `prefs.portalId` (default `'cuims_demo'`), loads `alerts`, `tasks`, `readNoticeIds`, and `savedUid`.
   - Initializes `NotificationService` + `BackgroundSyncService` and pushes cached timetable JSON to Android `HomeWidgetPreferences`.
2. **Portal Sync (`CuimsMohaliAdapter` or `DemoPortalAdapter`):**
   - Every HTTP request passes through `PortalTransport` → FIFO `OperationQueue` → jittered `Pacer` → `Dio` + `LenientCookieJar` (manual redirect hops) → `CuimsParsers` (DOM selectors from `PortalBundle`).
   - Resulting `AcademicSnapshot` is passed to `AcademicDatabase.saveSnapshot()`, which diffs against the previous snapshot (`SnapshotDiffEngine`), persists AES-256-GCM ciphertext, inserts `change_alerts`, updates `AppState`, and fires non-blocking widget & notification hooks.
3. **UI Read/Write:** All screens watch `appControllerProvider` (Riverpod `StateNotifier`). Mutations (`upsertTask`, `deleteTask`, `updatePreferences`, `markAllAlertsRead`, `markNoticeRead`) write synchronously to SQLite and emit a copied immutable `AppState`.

### Routing Structure (`apps/mobile/lib/app/router.dart`)
- **Public / Auth Routes** (redirect to `/home` when `hasSession == true`):
  - `/onboarding` → `OnboardingPage`
  - `/login` → `LoginPage`
- **Protected Shell Tabs** (redirect to `/onboarding` when `hasSession == false`; gated behind `BiometricLockOverlay` when `!state.isUnlocked`):
  - `/home` → `DashboardPage`
  - `/attendance` → `AttendancePage`
  - `/timetable` → `TimetablePage`
  - `/academics` → `AcademicsPage`
  - `/more` → `MoreHubPage`
- **Protected Pushed Routes:**
  - `/attendance/:code` → `SubjectDetailPage`
  - `/predictor` → `PredictorPage`
  - `/datesheet` → `DateSheetPage`
  - `/courses` → `CoursesPage`
  - `/fees` → `FeesPage`
  - `/hostel` → `HostelMessPage`
  - `/profile` → `ProfileIdCardPage`
  - `/notices` → `NoticesPage`
  - `/leaves` → `LeavesPage`
  - `/moocs` → `MoocsSwcPage`
  - `/planner` → `PlannerPage`
  - `/settings` → `SettingsPage`
- **Admin Routes:** **None** (no backend or admin panel exists).
- **Fallback:** `errorBuilder` shows `Route not found: ${st.uri}`.

---

## 3. FEATURE-BY-FEATURE AUDIT (ACTUAL STATUS)

Status tags: `[WORKING]` (end-to-end logic + persistence verified), `[PARTIAL]` (implemented but missing edge cases, live verification, persistence, or UI wiring), `[MOCK / PLACEHOLDER]` (hardcoded dummy data or stubbed).

| Feature / Module | Status | Exact File Path(s) | Reality Check / Notes |
|---|---|---|---|
| **Onboarding Screen** | `[WORKING]` | `apps/mobile/lib/features/onboarding/onboarding_page.dart` | Minimal, responsive, verified live on Pixel 9 (`Sign in` / `Demo Mode`). |
| **Demo Mode Sandbox** | `[MOCK / PLACEHOLDER]` | `packages/portal_engine/lib/src/adapters/demo/demo_portal_adapter.dart` | Hardcoded B.E. CSE student (`Aarav Sharma`, `23BCS10482`). Useful for testing/review, not real data. Works smoothly & persists encrypted snapshot. |
| **CUIMS Login (2-step + CAPTCHA)** | `[PARTIAL]` | `packages/portal_engine/lib/src/adapters/cuims/cuims_mohali_adapter.dart`, `net/portal_transport.dart`, `features/onboarding/login_page.dart`, `core/widgets/shared_widgets.dart` | Step 1 → slash-cookie `LenientCookieJar` → Step 2 `?identifier1=...` redirect → `GenerateCaptcha.aspx` PNG verified live (`200 OK`). **Step 3 POST (`btnLogin=LOGIN` → `StudentHome.aspx`) is NOT yet verified with real credentials.** Missing Step 2 check for invalid UID (no `#imgCaptcha`/password field); no remember-me toggle on LoginPage (always saves password). |
| **CAPTCHA OCR (Auto-solve)** | `[MOCK / PLACEHOLDER]` | `packages/portal_engine/lib/src/core/portal_adapter.dart` | Only the `CaptchaSolver` interface + manual `DialogCaptchaSolver` exist; no OCR implementation. |
| **Dashboard (Home)** | `[WORKING]` | `apps/mobile/lib/features/dashboard/dashboard_page.dart` | Overall ring, short-subject alerts, live Next Class countdown, 4 quick tiles, Today horizontal strip, Next Meal 1-liner. **Gap:** does not display `state.errorMessage` when a refresh fails. |
| **Attendance List & Search/Sort** | `[PARTIAL]` | `apps/mobile/lib/features/attendance/attendance_page.dart` | Search, sort (lowest/highest/A–Z), overall stats bar, safe-skip/must-attend pills work. **Regression:** mute/unhide icon button was removed in the minimal redesign, though the popup menu still offers `Show muted (N)` — no UI control can call `toggleHideSubject()`. |
| **Subject Detail & Inline Simulator** | `[WORKING]` | `apps/mobile/lib/features/attendance/subject_detail_page.dart` | Ring, KPIs, Attend/Skip steppers, holiday-aware recovery date, dot timeline, chronological report, PDF export work cleanly with Demo data. |
| **Full Attendance Report (Live CUIMS)** | `[MOCK / PLACEHOLDER]` | `packages/portal_engine/lib/src/adapters/cuims/cuims_mohali_adapter.dart:233-240` | `fetchFullAttendanceReport()` fetches HTML then **unconditionally returns `const PortalOk([])`**, and `fetchFullSnapshot()` never even calls it! Works only in Demo Mode. |
| **Smart Bunk Predictor** | `[WORKING]` | `apps/mobile/lib/features/predictor/predictor_page.dart`, `packages/portal_engine/lib/src/domain/attendance_predictor.dart` | Holiday- + timetable-aware "Can I skip tomorrow?", target % slider (60–95%), horizon (7–45d), attendance rate slider, recovery date. Uses bundle holidays (currently 5 hardcoded 2027 dates). |
| **Timetable (Day/Week + Free Slots + ICS)** | `[PARTIAL]` | `apps/mobile/lib/features/timetable/timetable_page.dart`, `packages/portal_engine/lib/src/domain/ics_exporter.dart` | Day strip, Week overview, free-slot gap pills (`>=30m`), and `.ics` sharing work. **Live parser** (`parseTimetable`) is tested against a synthetic fixture only — not verified on real CUIMS HTML. |
| **Marks & Bar Chart** | `[PARTIAL]` | `apps/mobile/lib/features/academics/academics_page.dart` | `fl_chart` bar chart, component breakdown, privacy blur toggle work. Live `parseMarks` assumes a fixed 5–6 column `#ContentPlaceHolder1_grdMain` layout (unverified on live CUIMS). |
| **Results, CGPA Trend & What-If Studio** | `[PARTIAL]` | `apps/mobile/lib/features/academics/academics_page.dart`, `packages/portal_engine/lib/src/domain/gpa_calculator.dart` | Demo trend chart, expandable semesters, and interactive What-If dropdowns work. **Live `parseResults()`** only reads `lblSem_0` (1 container, no `ddlSession` postback across semesters) and reuses `overallCgpa` as `sgpa`! What-If grade edits are ephemeral (not saved) and grading scale isn't customizable in UI. |
| **Exam Date Sheet + ICS Export** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`DateSheetPage`) | Displays schedule, days-left pill, `.ics` export (note: `IcsExporter.exportDateSheet` hardcodes exam start time `09:30` for 90 min regardless of `e.timeSlot`!). Days-left math uses `DateTime.now()` with time-of-day (off-by-one risk). No Regular/Reappear category dropdown postback for live CUIMS. |
| **Courses & Syllabus Plans** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`CoursesPage`) | Displays credit total & expandable topics. Live `parseCourses()` does not extract syllabus topics or course plan URLs (only code/name/credits/faculty/section). |
| **Fee Statements & PDF Receipts** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`FeesPage`), `core/services/pdf_export_service.dart` | Totals + ledger + PDF receipt share work. Live `parseFeeStatements()` uses brittle key-value lookup & unverified receipt column order; 3-column summary row can overflow on very narrow phones. |
| **Hostel Details & Weekly Mess Menu** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`HostelMessPage`), `config/cuims_bundle.json` | Hostel card + warden `tel:` link + weekly menu highlighting today. Mess menu is **sample static JSON** in `cuims_bundle.json` (not hostel-specific, no live fetch/voting). |
| **Profile, Mentor & Digital ID Card** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`ProfileIdCardPage`) | Styled ID card with QR encoding `p.uid`, mentor `tel:`/`mailto:`, academic details. **Does not display student photo (`photoUrl` / `photoBase64` parsed & stored but never rendered)**; QR is plain UID string, not an official CUIMS barcode. |
| **Notices & Delta Alerts Inbox** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`NoticesPage`), `local_db/lib/src/diff/snapshot_diff_engine.dart` | Delta alerts + read tracking work. Live `parseNotices()` only scrapes `[id*="lvActiveNotice"] [id*="lbltitleActive"]` titles (no body/date/sender, no Library/Important messages endpoint!). |
| **Leaves Tracker** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`LeavesPage`) | History + external browser links to official CUIMS forms work. Live `parseLeaves()` relies on fallback `table` selector and assumes 4 fixed columns (unverified live). |
| **MOOC Coordinators & SWC** | `[PARTIAL]` | `apps/mobile/lib/features/campus/campus_pages.dart` (`MoocsSwcPage`) | Coordinator `mailto:`/`tel:` + external SWC link work. Live `parseMoocCoordinators()` unverified on real HTML. |
| **Offline Homework, Notes & Reminders** | `[WORKING]` | `apps/mobile/lib/features/planner/planner_page.dart`, `local_db/lib/src/db/academic_database.dart` | Full SQLite CRUD (add, filter, complete, delete, subject link, due date) works. **Gaps:** cannot edit an existing task, no detail view for saved notes/details text (`details` is collected in modal and **never displayed** in the list tile!), reminder time hardcoded to `09:00 UTC` (timezone bug!). |
| **More Hub** | `[WORKING]` | `apps/mobile/lib/features/campus/more_hub_page.dart` | Clean 2-column grid linking all 11 secondary screens with live task/unread badges. |
| **Settings & Security** | `[PARTIAL]` | `apps/mobile/lib/features/settings/settings_page.dart` | Theme (System/Light/Dark/AMOLED), App Lock toggle, Hide CGPA, Class Reminders toggle, Target %, Auto-sync interval, Remote Bundle URL, Sign out, Reset Data work. **Missing:** Restore/Import backup UI, reminder lead-time picker (`classReminderMinutes` stuck at 10), error SnackBar on backup failure, confirmation dialog before `Reset Data` / `Sign out`. |
| **Encrypted Backup Export (`.cuabak`)** | `[PARTIAL]` | `packages/local_db/lib/src/crypto/field_cipher.dart`, `academic_database.dart:305-346` | Export encrypts `preferences`, `tasks`, and `snapshot` with PBKDF2 + AES-256-GCM and shares raw JSON string. **Bug:** `importEncryptedBackup()` **silently ignores `map['snapshot']`** (never restores academic data!) and has **no UI caller** at all. Export also skips `read_notices` and `change_alerts`. |
| **Remote Config Bundle Loader** | `[PARTIAL]` | `packages/portal_engine/lib/src/config/remote_bundle_loader.dart`, `app_controller.dart:353-362` | Ed25519 signature verification exists in library + unit test, **but `app_controller.dart` never passes `signatureUrl` or `ed25519PublicKeyBase64`!** `refreshRemoteBundle()` returns `true` even when fetch failed and fell back to existing bundle. |
| **Biometric App Lock** | `[PARTIAL]` | `apps/mobile/lib/features/onboarding/biometric_lock_overlay.dart`, `features/shell/main_shell.dart` | Locks cold start when enabled. **Does NOT re-lock on app resume** (`AppLifecycleState.resumed`), and `isDeviceSupported() == false` silently unlocks. |
| **Android Home Screen Widget** | `[PARTIAL]` | `apps/mobile/android/app/src/main/kotlin/com/cupulse/academics/widget/CuPulseTimetableWidget.kt` | Renders today's classes from `HomeWidgetPreferences`. **Missing:** tap-to-open-app `PendingIntent`, widget picker `previewLayout`, light-mode theme adaptation, and real-device verification. |
| **Background Periodic Sync** | `[PARTIAL]` | `apps/mobile/lib/core/services/background_sync_service.dart` | Demo Mode widget refresh works. **Broken for live CUIMS:** background isolate creates a new empty in-memory `LenientCookieJar` (cookies are never persisted to disk/Keystore), so `hasValidSession()` always returns `false`! Also ignores `prefs.remoteBundleUrl`. |
| **Local Notifications** | `[PARTIAL]` | `apps/mobile/lib/core/services/notification_service.dart` | Channels & scheduling wired, **but `tz.setLocalLocation()` is never called**, so `tz.local` defaults to **UTC** (shifts every class/task reminder by 5h 30m in India!). Also never requests runtime Android 13+ `POST_NOTIFICATIONS` permission! |
| **PDF Export (Attendance & Receipts)** | `[WORKING]` | `apps/mobile/lib/core/services/pdf_export_service.dart` | Clean printable PDFs generated via `pdf` + `printing`. (Attendance report table skips empty lectures cleanly; no unicode rupee glyph font embedded in fee PDF, uses `INR` safely.) |
| **Multi-Portal Extensibility** | `[PARTIAL]` | `packages/portal_engine/lib/src/core/portal_adapter.dart` | Clean `PortalAdapter` + `PortalRegistry` contract exists; only `cuims_mohali` and `cuims_demo` are registered. |

---

## 4. DATA MODEL, AUTHENTICATION & SECURITY

### Local Database Schema (`cu_pulse_v1.db`, SQLite WAL, `user_version = 1`)
| Table | Columns | Encryption Status |
|---|---|---|
| `encrypted_snapshots` | `portal_id` (PK), `fetched_at_iso`, `cipher_json` | `cipher_json` is **AES-256-GCM** encrypted (`{v, n, c, t}`); `portal_id` & `fetched_at_iso` plaintext. |
| `planner_tasks` | `id` (PK), `title`, `kind`, `details`, `subject_code`, `due_date_iso`, `is_completed`, `created_at_iso` | **Plaintext SQLite** |
| `change_alerts` | `id` (PK), `category`, `title`, `body`, `created_at_iso`, `is_read` | **Plaintext SQLite** |
| `read_notices` | `notice_id` (PK) | **Plaintext SQLite** |
| `app_preferences` | `key` (PK), `value_json` | **Plaintext SQLite** (contains `targetAttendance`, `themeChoice`, `hideCgpa`, `biometricLockEnabled`, `hiddenSubjectCodes`, `remoteBundleUrl`, `portalId`, etc.) |

### Secure Storage (`FlutterSecureStorage` — Android Keystore / iOS Keychain)
- `cupulse_db_aes256_key_v1` — Base64 random 256-bit AES key (generated via `Random.secure()`).
- `cupulse_cuims_uid` — Saved CUIMS UID.
- `cupulse_cuims_pass` — Saved CUIMS password (**stored, never read back** — unused for auto-relogin!).
- Cross-process plain `SharedPreferences` (`HomeWidgetPreferences`): `timetable_data` JSON (non-sensitive schedule pushed for the Android widget).

### Authentication, Sessions & Per-User Isolation
- **Single-device / single-active-account model:** No cloud accounts, no multi-user switcher.
- **Session persistence:** Cookies live strictly in **process memory** (`LenientCookieJar._byHost`). Restarting the app or running WorkManager loses the CUIMS session cookie immediately.
- **Switching accounts:** `signOut(wipeLocalData: false)` deletes saved credentials and clears memory cookies, **but leaves `encrypted_snapshots`, `planner_tasks`, `change_alerts`, and `read_notices` intact** — if Student B logs in on the same phone after Student A signed out without wiping, Student B inherits Student A's `planner_tasks`, `change_alerts`, and diff comparison against Student A's cached snapshot (potentially triggering bogus delta alerts exposing Student A's old attendance/marks!).

### Security & Privacy Gaps
1. **Unsigned remote config URL injection (High):** `RemoteBundleLoader` supports Ed25519 verification, yet `AppController.bootstrap()` and `refreshRemoteBundle()` omit `signatureUrl` and `ed25519PublicKeyBase64`. A user or attacker altering `remoteBundleUrl` can load arbitrary headers/selectors/baseUrl (`https://`) — combined with `CuimsMohaliAdapter.login()`, a malicious `baseUrl` could phish CUIMS credentials if the URL is changed!
2. **Release APK signed with debug keystore (High):** `apps/mobile/android/app/build.gradle.kts:29`.
3. **Database is NOT full-SQLCipher encrypted (Medium):** While snapshots are AES-256-GCM encrypted, `planner_tasks` (could hold private notes), `change_alerts` (literally contain attendance % and marks deltas like `"15.0 -> 17.0 / 20"`!), and `app_preferences` are **plaintext SQLite**.
4. **Incomplete sign-out data isolation (Medium):** `signOut(wipeLocalData: false)` leaks previous student's `change_alerts` & `planner_tasks` to the next login on a shared device.
5. **Biometric lock bypasses (Medium):** Only triggers on cold start, not on `AppLifecycleState.resumed`; no PIN fallback when device has no screen lock (`isDeviceSupported() == false` auto-unlocks).
6. **Android `allowBackup="false"` & `usesCleartextTraffic="false"` (Good):** System CA trust only, zero hardcoded secrets, zero exported helper Activities, zero ad/tracker SDKs, `--obfuscate` release flag verified working.
7. **`encryptedSharedPreferences` deprecation note (Low):** `flutter_secure_storage 9.2.4` uses Jetpack `EncryptedSharedPreferences`, which Google deprecated in favor of Tink/modern Keystore APIs (covered in newer `flutter_secure_storage` v10+).
8. **Missing `FLAG_SECURE` option (Low):** Optional screenshot blocking not provided when `biometricLockEnabled` or `hideCgpa` is active.
9. **Backup metadata / sharing (Low):** `.cuabak` shares raw encrypted JSON text via Android share sheet rather than saving an actual `.cuabak` file with MIME type; PBKDF2 uses 120,000 iterations (good, though running on main isolate can briefly jank low-end phones!).
10. **Strong positive:** Zero hardcoded API keys, zero analytics/ad SDKs, strict HTTPS check in `PortalTransport._isAllowedUri()`, zero `badCertificateCallback` bypasses.

---

## 5. UI/UX & MOBILE READINESS

### Responsiveness & Layout Audit
- **Verified visually on Pixel 9 (`1080×2424`):** `OnboardingPage` and `DashboardPage` render cleanly with zero overflow after the minimal redesign.
- **Potential small-screen / overflow risks (`320–360dp` widths or large accessibility font scale):**
  1. `campus_pages.dart:169-176` (`FeesPage`): 3-column `Row` (`Total Demand`, `Paid`, `Balance`) with `fontSize: 16` lacks `Expanded`/`FittedBox` — can overflow horizontally with large INR amounts (`₹12,45,000`) or 1.3× font scale.
  2. `dashboard_page.dart:76-100`: `MetricRing` (`84dp`) + `20dp` gap + `Wrap` is mostly safe, though tight at `320dp` with font scaling.
  3. `dashboard_page.dart:240` (`Today` horizontal card list): fixed `height: 92` can vertically clip on 1.3×–1.5× system font scale!
  4. `campus_pages.dart:408` (`ProfileIdCardPage`): fixed `QrImageView(size: 78)` beside `Expanded` works well on normal screens; very long names wrap cleanly.
  5. `more_hub_page.dart:33`: `childAspectRatio: 1.55` 2-column grid can feel cramped vertically if system font scale is raised to large/extra-large.
  6. `timetable_page.dart:152` & `attendance_page.dart`: clean use of `Expanded` and `maxLines: 1` + ellipsis.
  7. `SharedWidgets.DialogCaptchaSolver`: `AlertDialog` content is not scrollable — when the soft keyboard opens on compact phones, the CAPTCHA image + text field can get tight/overflow.
  8. `settings_page.dart`: uses `SwitchListTile` + `DropdownButton` cleanly, **but `_exportBackup()` and `_editBundle()` call `ctrl.dispose()` immediately after `await showDialog(...)`** while the dialog pop transition may still hold a frame reference to `TextField`.

### Loading, Empty, Validation & Error States
- **Loading states:** Top `LinearProgressIndicator` in `MainShell` during sync, button spinner on `OnboardingPage` & `LoginPage`. **Missing:** skeleton/progress stage label during live CUIMS multi-page sync (can take 8–15s across ~12 paced requests!).
- **Empty states:** Clean `EmptyHint` / fallback cards across almost every screen.
- **Form validation:** Present on `LoginPage` (`UID >= 4`, `Password non-empty`). **Missing:** `PlannerPage._showAddDialog()` silently ignores empty titles with no inline error; `SettingsPage._exportBackup()` silently aborts if passphrase `< 6` chars with no feedback; `SettingsPage._editBundle()` silently accepts invalid/non-HTTPS URLs with no feedback!
- **Error handling:** `DashboardPage` / `MainShell` **never render `state.errorMessage`** when `refreshSnapshot()` fails (failures vanish silently!). `SettingsPage._exportBackup()` has no `try/catch`. Services swallow exceptions silently via 9 empty `catch (_) {}` blocks — zero structured logging makes field bug diagnosis very hard.

### Navigation & First-Time User Experience
- **Strength:** Ultra-minimal, crisp 5-tab bar (`Home`, `Attendance`, `Timetable`, `Academics`, `More`), clear `Sign in` / `Demo Mode` entry, zero ads or dark patterns.
- **Gaps:**
  - Switching out of Demo Mode to real CUIMS requires `More → Settings → Sign out` (not obvious from the dashboard — no subtle `"Demo"` pill in header).
  - No `WillPopScope` / confirmation dialog before `Reset Data` or `Sign out` (1 accidental tap wipes everything!).
  - No Android 13+ notification permission prompt triggered when enabling Class Reminders or after first login (`NotificationService.requestPermission()` exists but is **never called anywhere in the app!**).
  - `CuPulseTimetableWidget` has no tap handler to launch the app and no preview image in the Android widget picker.

---

## 6. BUGS, TECHNICAL DEBT & SCALABILITY RISKS

### Verified Bugs
1. **`importEncryptedBackup()` drops the academic snapshot** (`packages/local_db/lib/src/db/academic_database.dart:322-346`) — restores only `preferences` & `tasks`, ignoring `map['snapshot']`.
2. **Timezone shift on all reminders (5h 30m wrong in IST!)** (`apps/mobile/lib/core/services/notification_service.dart:19,95,142`) — calls `tz_data.initializeTimeZones()` without `tz.setLocalLocation(...)`, leaving `tz.local == UTC`.
3. **Notification permission never requested** (`NotificationService.requestPermission()` has zero callers) — reminders & delta alerts silently never show on Android 13+!
4. **Live Background Sync always fails silently** (`apps/mobile/lib/core/services/background_sync_service.dart:40-41`) — instantiates a fresh `CuimsMohaliAdapter` with an empty in-memory cookie jar; `hasValidSession()` always returns `false`. Also ignores `prefs.remoteBundleUrl`.
5. **Silent data-wipe risk on partial CUIMS failure** (`packages/portal_engine/lib/src/adapters/cuims/cuims_mohali_adapter.dart:349-370`) — `.dataOrNull ?? const []` overwrites cached attendance/timetable/marks with empty lists if a single endpoint times out or expires mid-sync!
6. **`refreshRemoteBundle()` always returns `true` on valid HTTPS URL** (`apps/mobile/lib/core/state/app_controller.dart:353-361`) — because fallback has the same `bundleVersion`, `fetched.bundleVersion >= fallback.bundleVersion` is true even when the network fetch failed!
7. **Attendance mute/unhide regression** (`apps/mobile/lib/features/attendance/attendance_page.dart`) — popup shows `Show muted`, but the UI button to mute a subject was removed.
8. **Silent `Reset Data` / `Sign out` & cross-account alert leakage** (`settings_page.dart:141-155`, `app_controller.dart:382-396`).
9. **`DashboardPage` swallows refresh errors** (`state.errorMessage` never rendered outside Onboarding/Login).
10. **`PlannerPage` hides saved `details` notes** — field is captured on create and stored in SQLite, never displayed or editable afterward.
11. **`IcsExporter.exportDateSheet()` ignores `e.timeSlot`** — exports every exam at hardcoded `09:30–11:00`.
12. **`CuimsMohaliAdapter.fetchFullAttendanceReport()` returns hardcoded `const PortalOk([])`** (stubbed, never called).
13. **`CuimsMohaliAdapter.fetchResults()` reads only 1 container (`lblSem_0`)** and sets `sgpa = overallCgpa`.
14. **`TextEditingController.dispose()` immediately after `await showDialog(...)`** in `settings_page.dart` and `shared_widgets.dart` (risk of disposed-controller assertion during pop animation).
15. **`DialogCaptchaSolver` has no "Reload CAPTCHA" button** — if a CAPTCHA image is unreadable, the user must fail or cancel and restart Step 1.
16. **Notification task ID collision** (`3000 + task.id.hashCode.abs() % 900`) and silent cap at 60 weekly timetable slots (`2000..2059`).
17. **iOS missing required `Info.plist` keys** (`NSFaceIDUsageDescription` crash risk on Face ID, `LSApplicationQueriesSchemes`, `BGTaskSchedulerPermittedIdentifiers`, wrong display name `"Cu Pulse"`).
18. **`DateSheetPage` days-left off-by-one** (`dt?.difference(DateTime.now()).inDays` compares midnight against current clock time).

### Broken Files, Dead Code & Lint/Build Debt
- **Broken template examples:** `packages/portal_engine/example/portal_engine_example.dart` and `packages/local_db/example/local_db_example.dart` reference non-existent `Awesome()`.
- **Unused dependencies:** `cookie_jar`, `dio_cookie_manager`, `intl` in `packages/portal_engine/pubspec.yaml`; `cupertino_icons` in `apps/mobile/pubspec.yaml`.
- **Fragile `dependency_overrides`:** `image: 4.5.4` in `apps/mobile/pubspec.yaml` (due to `pdf 3.12` capping `archive <4.1` while `xml 7` conflicts with `flutter_local_notifications 19`).
- **AGP / Kotlin deprecation warning:** `home_widget 0.7.0+1` and `share_plus 10.1.4` still apply KGP directly (Flutter warns future versions will fail).
- **Duplicate bundle file:** `config/cuims_bundle.json` and `apps/mobile/assets/cuims_bundle.json` are manual copies (currently identical SHA-256 `37F9D5D2...`, no sync check/script).
- **9+ silent empty `catch (_) {}` blocks** in `background_sync_service.dart`, `notification_service.dart`, `widget_sync_service.dart`, and `remote_bundle_loader.dart`.
- **No Git repo / no CI.**
- **Monolithic file:** `apps/mobile/lib/features/campus/campus_pages.dart` packs 8 pages (739 LOC) in a single file.
- **Test coverage gap:** Only 19 total tests (14 `portal_engine`, 3 `local_db`, 2 `mobile` widget tests); **zero golden tests against real captured CUIMS HTML**, zero tests for `CuimsMohaliAdapter.login()`, `AppController`, `PlannerPage`, `PredictorPage`, `AcademicsPage`, or `importEncryptedBackup()`.
- **Minor comment note:** `README.md` mentions `Drift` in one spot / `local_db` uses `sqlite3` directly (verify doc accuracy).

### Hardcoded Assumptions That Will Break for Other Students
- **University / Campus:** Hardcoded to CU Mohali (`https://students.cuchd.in`) — CULKO, CGC, and other campuses aren't registered.
- **Academic Calendar & Mess Menu:** Hardcoded to `Even Semester 2026-27` (`2027-01-11` to `2027-05-15`), only 5 sample holidays, and one generic hostel menu (not differentiated by Boys/Girls/Zakir/NC/LC/Sukna hostels).
- **Grading Scale:** `GpaCalculator.defaultCuScale` is hardcoded (not editable for programs with different scales like Architecture/Law/MBA).
- **CUIMS DOM & Column Indices:** `CuimsParsers` assumes fixed column positions (e.g., 8-column or 5-column attendance, 4-column leave table, 6-column marks table) — different programs/semesters/reappear views or portal updates will misparse silently!
- **Demo persona & dates:** `DemoPortalAdapter` hardcodes `Aarav Sharma`, `23BCS10482`, `2023–2027`, and `2026/2027` dates; `AppPreferences.portalId` defaults to `'cuims_demo'`.
- **Course code regex:** `\b(?:\d{2}[A-Z]{2,5}-?\d{3}[A-Z]?|[A-Z]{2,5}-?\d{3,4}[A-Z]?)\b` may miss 4-digit or unusual elective/honors codes.
- **Timetable time parser:** Defaults to `'09:30'–'10:20'` when time range regex fails instead of skipping/flagging parse errors.
- **PDF & Currency:** Hardcoded `en_IN` / `₹` (fine for CU India, worth noting for international expansion).

### Scalability & Quota Risks at 1,000–10,000+ Concurrent Students
- **Good news (zero cloud cost!):** Because CU Pulse has **no backend proxy**, cloud server cost and DB quota risk are literally **$0/month** even at 50,000 students.
- **Real bottleneck #1 — CUIMS Portal Rate-Limiting / IP Blocking:** Every student's full sync makes ~12 sequential HTTPS requests (with `450–700ms` pacing). Peak spikes (e.g., **8:30 AM Monday** or **result declaration day**) across thousands of phones behind **shared campus Wi-Fi NAT IPs** could trigger CUIMS WAF/Cloudflare rate-limits or server slowdowns! Mitigation: exponential backoff, jittered background sync windows, manual-sync cooldowns (e.g. 60s), and **partial refresh** (refresh just Attendance/Timetable instead of all 12 endpoints every time).
- **Real bottleneck #2 — Remote Bundle CDN:** Host `cuims_bundle.json` on **Cloudflare Pages** (unlimited free bandwidth/requests) rather than GitHub Raw (rate-limited at high traffic!), and cache with `ETag` / `If-None-Match` + 24h TTL.
- **Real bottleneck #3 — Release APK Maintenance / Silent Scraper Breakage:** Without crash/parse-error telemetry (opt-in anonymous error counts, no PII), if CUIMS changes a single table column, you won't know until Play Store 1-star reviews arrive.
- **Device performance risk:** PBKDF2 `120,000` iterations and JSON encryption/decryption run on the main UI isolate — noticeable frame drops on budget Android phones (move to `Isolate.run()`).

---

## 7. STUDENT-LAUNCH READINESS GAP ANALYSIS

### P0 — Launch Blockers (Must Fix Before Any External Student Uses It)
1. **End-to-end live CUIMS verification & parser hardening:** Test `CuimsMohaliAdapter` against real CUIMS accounts across multiple branches/semesters (hosteller + day scholar + reappear). Fix Step 2 invalid-UID detection, multi-semester `fetchResults()` (`ddlSession` postback), `fetchFullAttendanceReport()`, and real notice/library/leaves/marks/timetable HTML fixtures with golden unit tests.
2. **Prevent partial sync data wipes:** In `fetchFullSnapshot()`, preserve previous cached section data when an individual endpoint fails instead of overwriting with `const []`, and surface a clear error banner/SnackBar in `MainShell`/`DashboardPage`.
3. **Wire Ed25519 signature verification + host remote bundle on Cloudflare Pages:** Pin a real Ed25519 public key in the build, require `.sig` verification for remote bundles (reject untrusted/unsigned `baseUrl` overrides!), and fix `refreshRemoteBundle()`'s return status bug.
4. **Fix Timezone & Notification Permission bugs:** Add `flutter_timezone` + `tz.setLocalLocation(...)` so reminders fire in IST (not UTC!), and call `NotificationService.requestPermission()` on Android 13+.
5. **Fix `signOut()` data isolation & confirmation dialogs:** Clear previous student's `change_alerts`/`read_notices`/`encrypted_snapshots` on account switch; add confirmation dialogs before `Sign out` and `Reset Data`.
6. **Production Release Signing, App Icon & Legal Compliance:** Initialize Git repo + CI, configure `key.properties` with a real upload keystore (remove debug signing from release!), replace default Flutter launcher icons, add **in-app Privacy Policy & Terms links** + feedback/bug-report link (required for Play Store/App Store approval).
7. **Fix `importEncryptedBackup()` snapshot restore + add Restore UI** (or temporarily hide Backup Export until Restore is proven end-to-end so students don't rely on half-wired backups!).
8. **Fix iOS `Info.plist` (if launching iOS)** or explicitly scope v1 launch to Android-only (`CFBundleDisplayName`, `NSFaceIDUsageDescription`, `LSApplicationQueriesSchemes`, `BGTaskSchedulerPermittedIdentifiers`).
9. **Fix `BiometricLockOverlay` resume locking** (`WidgetsBindingObserver`) and avoid silent unlock when `local_auth` throws.

### P1 — Polish & Core Experience (Right After Launch for Retention)
1. **Persist session cookies cleanly** (Keystore-encrypted) so `BackgroundSyncService` actually works for live CUIMS students and respects `prefs.remoteBundleUrl` — plus add a subtle `"Demo"` chip & 1-tap `"Switch to CUIMS"` button on Dashboard.
2. **Restore Attendance mute/unhide button**, add `"Reload CAPTCHA"` in `DialogCaptchaSolver`, fix `PlannerPage` details viewing + editing + validation, fix `DateSheetPage` days-left off-by-one + `IcsExporter` exam times, fix `SettingsPage` controller disposal & missing form error messages.
3. **Partial / smart refresh + cooldowns** (pull-to-refresh on Attendance only refreshes Attendance, Timetable only Timetable, etc. — 10× faster and kinder to CUIMS servers under campus Wi-Fi NAT!).
4. **Render real student profile photo** on `ProfileIdCardPage`, add tap-to-open `PendingIntent` + preview image to `CuPulseTimetableWidget`, and move AES/PBKDF2 crypto to `Isolate.run()`.
5. **Encrypt entire local SQLite DB (SQLCipher)** or encrypt `planner_tasks` and `change_alerts` payloads so marks/attendance alerts aren't plaintext on rooted devices.
6. **Opt-in anonymous crash & parse-health telemetry** (e.g., Sentry free tier or Firebase Spark Crashlytics — zero PII/credentials) so broken CUIMS selectors are detected immediately.
7. **Repo hygiene & automated checks:** Delete broken `example/*_example.dart` files, remove unused deps (`cookie_jar`, `dio_cookie_manager`, `intl`, `cupertino_icons`), split `campus_pages.dart` into separate feature files, add a build check ensuring `config/cuims_bundle.json == apps/mobile/assets/cuims_bundle.json`, and expand widget/unit tests.

### P2 — Future Growth (Nice-to-Have Features & Optimizations)
1. **Pluggable Captcha OCR** (unbundled Play Services ML Kit or tiny quantized TFLite model behind `CaptchaSolver`) to make logins/refreshes near-instant without adding ~12 MB bloat.
2. **Hostel-specific Mess Menus & Community Updates** (via Supabase Free Tier or Cloudflare Workers + D1 when ready for social features: outdated-menu voting, verified student submissions).
3. **Additional University Adapters** (`CULKO`, `CGC ERP`, and Manual/Generic mode) plugging straight into the existing `PortalRegistry`.
4. **iOS WidgetKit Extension** + Android Material You / light-dark adaptive widget themes.
5. **Customizable GPA Grading Scales & Saved What-If Scenarios** (persist target grades across restarts, support SGPA goal back-calculation).
6. **Upgrade `home_widget` & `share_plus`** once KGP-free Built-in Kotlin versions stabilize; resolve `pdf`/`xml`/`image` override once `flutter_local_notifications` supports `xml 7`.
7. **Optional E2E-encrypted Notes / Peer Sharing & Campus Calendar Sync** (once user base justifies adding a lightweight free-tier cloud layer).

---

*Audit completed strictly read-only against the workspace state on 2026-12-27. Zero application files were modified.*
