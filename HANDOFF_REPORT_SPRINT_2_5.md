# CU Pulse — Sprint 2.5 Handoff Report

**Repository:** `C:\DRIVE_D\Collegia\cu_academic_manager`  
**Package / App ID:** `com.cupulse.academics`  
**Branch:** `master` (`HEAD` = `b546bd1`)  
**Date:** 2026-12-27

---

## 1. Exact Root Cause Found

### Forensic Checks Executed
1. **Git Diff (`2e2278c..25eda81`):**
   - `PortalTransport.postJson()` passed `contentType: 'application/json; charset=UTF-8'` and `X-Requested-With: XMLHttpRequest` strictly inside per-request `Options(...)`; it did **not** mutate `_dio.options.headers`. Confirmed by a new loopback `HttpServer` unit test verifying neither header leaks onto subsequent `get()` requests.
   - `Uri.parse('https://students.cuchd.in').resolve('/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==')` preserved `?type=etgkYfqBdH1fSfc255iYGw==` verbatim (no percent-encoding corruption of `==`).
   - Added defensive `LenientCookieJar` guard (`ignoreEmptyDeletes: true`) on `/error.html` responses and `onError` responses so an error page can never clear existing session cookies.
2. **Sidebar & `UIMSHome4.0.js?version=4.2` Audit:**
   - All 10 tested `<a class='a-uims-nav' href='...'>` links in `step4_student_home.html` match `config/cuims_bundle.json` v2 verbatim (no hidden `onclick` AJAX call, no `MenuId` query parameter, no JS pre-fetch).
   - Decoded `UIMSHome4.0.js` string table (`_$_271e`, 824 entries): confirmed zero `.a-uims-nav` click interceptors.
3. **Smoking-Gun Evidence (`ul#menu-content` Disappearance):**
   - `step4_student_home.html` (`16:09:22.022`, `273,926` chars) and `notices.html` (`16:09:23.776`, `273,926` chars): **`<ul id="menu-content">` populated with all `110` `.a-uims-nav` sidebar links**.
   - `16:09:24.040`–`16:09:24.607`: Sprint 2 called `POST /StudentHome.aspx/DisplayAnnouncements` and `POST /StudentHome.aspx/DisplayStudentMyMessages` **at Step 1** (before any module pages). Both returned `<form method="post" action="../StudentHome.aspx">` fragments (confirming server-side `Server.Execute` execution).
   - `profile.html` (`16:09:25.790`, **`143,606` chars** vs Capture #1's **`185,596` B**): **`<ul id="menu-content"></ul>` was EMPTY (`0` `.a-uims-nav` links, `46` chars inner HTML)**. The menu disappeared **before** `attendance.html` was even requested.
   - Immediately afterward (`16:09:26.219`–`16:09:31.557`), **every remaining page** (`attendance`, `timetable`, `marks`, `results`, `datesheet`, `courses`, `fees`, `hostel`, `hostel_leave`, `moocs`) redirected to `/error.html` — and `BackgroundSync` 11 seconds later (`21:39:42 IST`) also got `/error.html` on **all 11 pages including `profile.html`**, even though `hasValidSession()` (`CUBITMessages`) returned `true`.
   - **Note:** Because Capture #2 did not yet record `redirectChain` / `receivedSetCookieNames`, Sprint 2.5 **both** reorders `fetchFullSnapshot()` (proven SSR pages `profile`, `timetable`, `marks`, `results` -> `attendance` -> `dateSheet`..`moocs` -> `DisplayAnnouncements`/`DisplayStudentMyMessages` **LAST**, reusing `StudentHome.aspx` HTML without re-GETting it) **and** adds zero-PII HTTP forensic tracing (`PortalHttpTrace`) to `summary.json` so Capture #3 reveals the exact cookie/redirect headers if any endpoint still hits `/error.html`.
4. **Bonus Bug Found in `logcat` (Fixed):**
   - `WidgetSyncService.androidWidgetName` was `'CuPulseTimetableWidget'`, causing `ClassNotFoundException: com.cupulse.academics.CuPulseTimetableWidget`. Fixed to `'widget.CuPulseTimetableWidget'` matching `com.cupulse.academics.widget.CuPulseTimetableWidget`.

### Dynamic Menu & Transport Hardening Applied
- `CuimsMohaliAdapter._extractDynamicMenu()` reads real `a.a-uims-nav[href]` links directly from `StudentHome.aspx` so session-rendered query params always take precedence over defaults.
- `CuimsMohaliAdapter.fetchNotices()` reuses `_cachedHomeHtml` from the `LandingPage.aspx` -> `bntNavigate` -> `StudentHome.aspx` handshake instead of issuing a duplicate `GET /StudentHome.aspx`.
- `PortalTransport.postJson()` sets explicit `Accept: application/json, text/javascript, */*; q=0.01` per-request (matching jQuery AJAX), and records `PortalHttpTrace` (`requestedPath` with static `?type=` kept and other query values `<MASKED>`, `redirectChain`, sorted `sentCookieNames` only, `receivedSetCookieNames` with `{empty, expired}` flags only, path-only `sentReferer`, custom `sentHeaders` names only).
- `DebugCaptureService.saveHtml()` persists `httpTrace` strictly inside `kDebugMode` (never stores cookie values, query tokens, passwords, or PII).

---

## 2. Announcements & Messages Parser Fixes

| Captured Response | Root Cause of `parsedCount: 0` | Fix Applied | Verified Local Count (Zero PII) |
| --- | --- | --- | --- |
| `debug_captures/announcements_webmethod.json` (`3,069 B`) | `<div id="div_Announcements">` genuinely contained only inline `<style>` tags right now (zero active announcements); parser also didn't strip `<style>`/`<script>` before fallback text reads. | Strip `style, script, noscript, select` before extraction; skip empty/no-record states cleanly. | **`0`** (accurate — genuinely empty) |
| `debug_captures/messages_webmethod.json` (`4,850 B`) | CUIMS uses **`<div class="divStudentMyMessages">`** (**class selector**, NOT `#divStudentMyMessages` ID!), wrapping `<div class="scroll-bar imp-msg-list"><ul><li><p>1.<span>...</span></p></li></ul></div>` and `<div class="imp-msg-footer">` (`Leave Message`, `Other Message`). | Added `parseStudentMessagesWebMethod()` (with `parseMyMessagesWebMethod()` alias) matching `.divStudentMyMessages .imp-msg-list`, removing `.imp-msg-footer` / `script` / `style`, stripping numeric prefixes (`1.`), and extracting bold sender tags & dates. | **`1`** (`hasSender=true`, `firstBodyLen=303`) |

Updated scrubbed golden fixtures:
- `packages/portal_engine/test/fixtures/announcements_webmethod.json`
- `packages/portal_engine/test/fixtures/messages_webmethod.json` (new)

---

## 3. Verification & Commits

- **Commit:** `b546bd1` — `fix: sprint 2.5 - resolve CUIMS error.html regression, fix notices parsers & add HTTP trace` (10 files changed, `+625 / -75`, includes `HANDOFF_REPORT_SPRINT_2.md`).
- **Bundle SHA-256 Match:**
  - `config/cuims_bundle.json`: `46F06E81C24E637C10304407FEE2D260938F6358857A5E2EDE6473FAF129D74F`
  - `apps/mobile/assets/cuims_bundle.json`: `46F06E81C24E637C10304407FEE2D260938F6358857A5E2EDE6473FAF129D74F`
- **Verification Results:**

| Package | `flutter analyze` | `flutter test` |
| --- | --- | --- |
| `packages/portal_engine` | `No issues found!` | **34 passed / 0 failed** (+4 new tests: messages WebMethod, empty announcements, cookie error-page guard & URI masking, `postJson` header non-leakage) |
| `packages/local_db` | `No issues found!` | **4 passed / 0 failed** |
| `apps/mobile` | `No issues found!` | **2 passed / 0 failed** |

- **Git Hygiene:** `debug_captures/` strictly ignored; zero PII in tracked files or this report.

---

## 4. Emulator Ready & Capture #3 Steps

- **Device:** `Pixel_9` (`emulator-5554`, API 35, `x86_64`) — updated Sprint 2.5 debug APK (`com.cupulse.academics`) built and launched (see final chat status for window focus check).

### Capture #3 Instructions
1. Open **CU Pulse** on `Pixel_9`. If still signed in from Capture #2, tap **More → Settings → Sign out**.
2. On **Sign in**, enter your **UID** only and tap **Collect 20 CAPTCHA Samples** (`DEBUG ONLY` — no password sent) to capture 20 reload images + luminance histograms for Sprint 3 offline OCR.
3. Enter **UID + Password**, confirm **Capture Debug Diagnostics** is **ON**, tap **Sign in**, solve the CAPTCHA, and wait for sync to finish.
4. *(Optional)* Open **More → Mess Code** to verify the live rotating high-contrast white barcode.
5. Pull all captures + zero-PII `httpTrace` metadata + `captcha_samples/`:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\DRIVE_D\Collegia\cu_academic_manager\scripts\pull_debug_capture.ps1" -Device emulator-5554
```
