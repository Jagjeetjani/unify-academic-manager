# CU Pulse — Sprint 2 Handoff Report

**Repository:** `C:\DRIVE_D\Collegia\cu_academic_manager`  
**Package / App ID:** `com.cupulse.academics`  
**Branch:** `master` (`HEAD` = `25eda81`)  
**Date:** 2026-12-27

---

## 1. Git Commits & Verification Results

### Commit History
| Commit | Message | Scope |
| --- | --- | --- |
| `021f1de` | `feat: sprint 2 phase A - real CUIMS handshake, JSON WebMethods & error guard` | 18 files (`+1849 / -279`), including `CUIMS_FULL_SITE_MAP.md` & `HANDOFF_REPORT_SPRINT_1.md` |
| `a702172` | `feat: sprint 2 phase B - live SSR/UpdatePanel parsers, CBT scrubbing & golden tests` | 6 files (`+868 / -191`) + 4 JSON/TXT scrubbed fixtures |
| `41ff41f` | `feat: sprint 2 phase C - live rotating hostel mess meal barcode` | 17 files (`+676 / -2`), including `mess_barcode_page.dart` + `.gitignore` exception `!packages/portal_engine/test/fixtures/*.html` + 5 scrubbed HTML fixtures |
| `25eda81` | `feat: sprint 2 phase D - debug captcha sampler & binary pull update` | 2 files (`+183`) |

### Bundle Sync & Script Checks
- **`config/cuims_bundle.json` SHA-256:** `46F06E81C24E637C10304407FEE2D260938F6358857A5E2EDE6473FAF129D74F`
- **`apps/mobile/assets/cuims_bundle.json` SHA-256:** `46F06E81C24E637C10304407FEE2D260938F6358857A5E2EDE6473FAF129D74F` (**100% identical**; also enforced by unit test `Bundle Sync Guard` against `PortalBundle.cuimsDefault()`, `bundleVersion: 2`)
- **`scripts/pull_debug_capture.ps1`:** PowerShell parser syntax check passed (`PS1 syntax OK`); recursively pulls `captcha_samples/` and validates JPEG (`FF D8 FF`) / PNG (`89 50 4E 47`) magic bytes.

### Final Verification Results (`flutter pub get` + `flutter analyze` + `flutter test`)
| Package | `flutter analyze` | `flutter test` | Notes |
| --- | --- | --- | --- |
| `packages/portal_engine` | `No issues found!` | **30 passed / 0 failed** | Adds Bundle Sync Guard, 9 scrubbed golden fixtures (Profile, Timetable, Marks UpdatePanel Delta, Results, Attendance `GetReport`, `GetFullReport` `Task<string>`, Announcements WebMethod, Date Sheet CBT scrub, `error.html`), 5-col courses, 4-col receipts, hostel, hostel leaves, 7-col MOOCs, JPEG/PNG magic detection, Demo mess barcode |
| `packages/local_db` | `No issues found!` | **4 passed / 0 failed** | AES-256-GCM field cipher, `.cuabak` passphrase rejection, legacy plaintext task read, account isolation, atomic export -> wipe -> import round-trip |
| `apps/mobile` | `No issues found!` | **2 passed / 0 failed** | Onboarding minimal UI & authenticated Demo Dashboard |

- **Debug Build (`android-x64`):** Succeeded (`264.8s`). Pre-existing non-blocking Gradle warning remains for `home_widget` (`0.7.0+1`) and `share_plus` (`10.1.4`) applying KGP directly.
- **Privacy & Git Hygiene:** `debug_captures/` remains strictly git-ignored; zero PII appears in any fixture, commit, or report.

---

## 2. Completed Changes Map

### Phase A — Session Handshake, Security Guards, Bundle Sync & Real JSON WebMethods (`021f1de`)
- Canonical v2 endpoints synced across `config/cuims_bundle.json`, `apps/mobile/assets/cuims_bundle.json`, and `PortalBundle.cuimsDefault()`:
  - Added `/LandingPage.aspx`, `/StudentHome.aspx`, `/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==` (Regular), `?type=oWDaGIEioz7J86XGgqG4pg==` (Winter), Winning Camp, Reappear Marks, `/frmStudentHostelMessEntry.aspx`, `/frmStudentHostelLeave.aspx`.
  - Removed dead `/comprehensive_stud_report.aspx`, `/frmStudentMedicalLeaveApply.aspx`, and `/frmStudentGeneralLeaveApply.aspx`.
- `PortalTransport.postJson()` added with `Content-Type: application/json; charset=UTF-8` and `X-Requested-With: XMLHttpRequest`.
- `WebFormsHelper` enhanced with `isErrorPage()`, `parseUpdatePanelDelta()`, `extractDeltaHiddenFields()`, and `detectImageExtension()`.
- `CuimsMohaliAdapter`:
  - Two-step login refactored into `_startTwoStepLogin()` + `_reloadCaptchaPostback()` (`__doPostBack('lnkupCaptcha', '')`, updating ViewState + fetching fresh `GenerateCaptcha.aspx?<NEW_TICKS>`).
  - Step 3 completes `LandingPage.aspx` -> `bntNavigate` postback -> `StudentHome.aspx` **before** fetching any module pages, sending `Referer: https://students.cuchd.in/StudentHome.aspx`.
  - `hasValidSession()` checks `POST /StudentHome.aspx/CUBITMessages` (`{"Type":"c"}`) with `GET /StudentHome.aspx` fallback (**never** calls `GET /Login.aspx`, which clears `ASP.NET_SessionId`).
  - Strict `/error.html` & login-redirect guard returning `PortalErr` instead of `PortalOk([])`.
  - `postWebMethod()` helper powering `GetReport`, `GetFullReport` (lazy per-subject via `SubjectDetailPage`), `DisplayAnnouncements`, and `DisplayStudentMyMessages`.
  - `SubjectAttendance.encryptCode` added and persisted for `GetFullReport`.
  - Lazy `fetchDutyLeaves()` (`refreshDutyLeaves()` in `LeavesPage`) keeps full sync fast (skipping the ~13s Duty Leave SSR during normal sync).
- `DebugCaptureService` & `scripts/pull_debug_capture.ps1` updated for JPEG/PNG auto-detection and recursive `captcha_samples/` transfer (preserving `debug_captures/browser_crawl/`).

### Phase B — Verified Live SSR / UpdatePanel Parsers & Anonymized Golden Tests (`a702172`)
- `packages/portal_engine/lib/src/adapters/cuims/cuims_parsers.dart`:
  - **Profile:** Parses `#ContentPlaceHolder1_lbl*`, inline base64 `#ContentPlaceHolder1_imgStu` (`photoBase64`), `#ContentPlaceHolder1_gvStudentContacts` (prefers `'Student'` row over `'Mother'`), and `#ContentPlaceHolder1_gvStudentMentor`.
  - **Timetable:** Maps `#ContentPlaceHolder1_grdCourseDetail` (`Course Code -> Title`), parses `<CODE>:<L|P|T>::GP-<GRP>: By <FACULTY>(<EMP>) at <ROOM>`, and converts 12h afternoon PM ranges (`1:40 - 2:30 PM` -> `13:40`–`14:30`) while keeping noon-spanning (`11:10 - 12:00 PM` -> `11:10`–`12:00`).
  - **Marks:** Parses UpdatePanel Delta responses (`X-MicrosoftAjax: Delta=true`) and `#accordion` `<h3>` + 3-col tables (`Exam Description`, `Max. Marks`, `Marks Obtd.`).
  - **Results:** Parses ALL semesters in `#ContentPlaceHolder1_wucResult1_dlResult` ascending chronologically with distinct real per-semester `SGPA`, overall `CGPA`, and `Qualified` grades.
  - **Date Sheet:** Parses real 12-col layout and **strictly scrubs `amcatglobal.aspiringminds.com/?data=...` auto-login query tokens** down to `Online-CBT (Block X)` / `Online-CBT`.
  - **Courses, Fees, Hostel, Hostel Leave & MOOCs:** Aligned with real 5-col `gvMyCourses`, 4-col `gvAccountStudentReceiptList`, `Hostel Status`/`Seater`/`Hostel Name`/`Room No`, 6-col `Previous Leave`, and 7-col MOOC directory.
- 9 scrubbed PII-free golden fixtures created under `packages/portal_engine/test/fixtures/` (note: `.gitignore` updated with `!packages/portal_engine/test/fixtures/*.html` in `41ff41f` so HTML fixtures stay tracked).

### Phase C — Live Rotating Hostel Mess Meal Barcode (`41ff41f`)
- `MessBarcodeToken` transient model (never serialized to SQLite/JSON/logs) + `PortalAdapter.fetchMessBarcode()`.
- `CuimsMohaliAdapter.fetchMessBarcode()` calls `POST /frmStudentHostelMessEntry.aspx/GetBarcode` (empty body, JSON headers) -> checks `sessionExpired` -> fetches `GET /Barcode.ashx?code=<URLENCODED>&t=<EPOCH_MS>` bytes.
- `DemoPortalAdapter.fetchMessBarcode()` returns a sample token rendered with `_DemoBarcodePainter`.
- `apps/mobile/lib/features/campus/mess_barcode_page.dart`:
  - Route `/mess-barcode`, linked from `HostelMessPage`, `MoreHubPage`, and `DashboardPage` (when hostel is allocated).
  - Forced pure-white high-contrast scanner card even in Dark/AMOLED mode.
  - Polls every 5 seconds strictly while mounted & resumed (`WidgetsBindingObserver` pauses timer when backgrounded), with 1s countdown indicator, manual Refresh button, and clean `"Session expired — Sign in to refresh barcode"` prompt.

### Phase D — Debug CAPTCHA Dataset Collector & Pull Script (`25eda81`)
- `CuimsMohaliAdapter.collectCaptchaSamples()` runs Step 1 -> Step 2 (UID only, **never submits password**) and triggers `lnkupCaptcha` postback 19 times spaced 800ms apart.
- `AppController.collectCaptchaSamplesDebug()` (strictly `kDebugMode`) saves `captcha_sample_01.jpg`..`captcha_sample_20.jpg` in `cuims_debug_capture/captcha_samples/`, decodes dimensions and 4-bucket luminance histograms (`ink_0_39`, `gap_40_159`, `grid_160_199`, `bg_200_255`) using `dart:ui`, computes FNV-1a uniqueness hashes, and writes `captcha_samples_summary.json` (zero passwords/UIDs/cookies).
- Subtle `DEBUG ONLY` button **"Collect 20 CAPTCHA Samples"** appears on `LoginPage` once a UID (`>= 4` chars) is entered.

---

## 3. Live Parser Results on Existing Local Captures (Zero PII)

Executed directly via `dart run` against `debug_captures/` (only structural counts/booleans printed):

| Module / Capture File | Result | Notes |
| --- | --- | --- |
| **Profile** (`profile.html`) | **11/11 fields extracted** (`hasName`, `hasProgram`, `hasSem`, `hasSection`, `hasBatch`, `hasDob`, `hasBlood`, `hasEmail`, `hasPhone`, `hasMentor`, `hasPhotoB64=true`, `photoB64Len=28980`) | `Student` contact row selected over `Mother` row |
| **Timetable** (`timetable.html`) | **`19/19` slots**, `19/19` mapped full subject titles, `12` afternoon 24h slots, `19/19` rooms & faculty | Verified exact `HH:mm` 24h conversion |
| **Results** (`results.html`) | **`2` semesters**, **`19` total subjects**, **`2` distinct real SGPAs**, `hasOverallCgpa=true` | Chronological ascending order |
| **Marks** (`marks.html` initial GET) | `0` subjects (expected empty accordion on initial GET) | Live UpdatePanel Delta POST (`PreviousSession-26271`) triggers on Capture #2 |
| **Notices** (`notices.html` SSR fallback) | `0` SSR items | Live `DisplayAnnouncements` / `DisplayStudentMyMessages` JSON WebMethods trigger on Capture #2 |
| **Error Guard** (`attendance.html` = `error.html`) | `isErrorPage=true` | Guaranteed `PortalErr` instead of silent empty list |

---

## 4. Emulator Ready & Exact User Test Steps

- **Emulator:** `Pixel_9` (`emulator-5554`, API 35, `x86_64`) booted (`sys.boot_completed=1`), Sprint 2 debug APK (`com.cupulse.academics`) installed and running in foreground with zero `AndroidRuntime:E` / `flutter:E` errors.

### Recommended Test Pass (Capture #2 + Live Mess Barcode + 20 CAPTCHA Samples)
1. **Collect 20 CAPTCHA Samples (optional first, no password sent):**
   - If signed in, tap **Settings → Sign out** (or open `/login`).
   - Enter your **UID** only -> tap **"Collect 20 CAPTCHA Samples"** (`DEBUG ONLY`). Wait ~20s for `"Saved 20 samples..."`.
2. **1 Live CUIMS Sign-In (Capture #2):**
   - Enter your **UID** + **Password**, ensure **"Capture Debug Diagnostics"** is **ON**, tap **Sign in**, solve the CAPTCHA (optionally tap **Reload CAPTCHA** once to verify `lnkupCaptcha` postback reload!), and let sync complete.
3. **Verify Real Live Screens:**
   - Check **Home / Attendance** (`GetReport`), tap into a subject (`GetFullReport` lazy lecture dots), **Timetable** (full titles & 24h times), **Academics → Marks & Results**, **Profile & ID** (real photo), **Notices**, **Date Sheet**, **Courses**, **Fees**, **Hostel**.
   - Open **More → Mess Code** (or **Hostel & Mess → Live Mess Meal Code**) to verify the rotating high-contrast white barcode card refreshes every 5s!
4. **Pull All Captures + 20 CAPTCHA Samples (Binary-Safe):**
   ```powershell
   powershell -ExecutionPolicy Bypass -File "C:\DRIVE_D\Collegia\cu_academic_manager\scripts\pull_debug_capture.ps1" -Device emulator-5554
   ```
5. Confirm `[JPEG OK]` on `captcha_*.jpg` and `captcha_samples\captcha_sample_*.jpg`, and inspect `debug_captures\summary.json` + `debug_captures\captcha_samples\captcha_samples_summary.json` to start **Sprint 3 (Offline CAPTCHA OCR + live polish on any remaining edge-case parsers)**.
