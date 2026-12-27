# CUIMS Full Site Map & Technical Blueprint (`https://students.cuchd.in`)

**Scope:** Exhaustive, read-only reconnaissance crawl of the authenticated Chandigarh University Mohali student portal (`https://students.cuchd.in`), combined with structural inspection of locally captured HTML/JPEG artifacts under `debug_captures/` (git-ignored).  
**Safety & Privacy Verification:** Zero write/state-changing actions performed (no Submit/Save/Apply/Pay/Confirm/Delete/Upload/Register/OTP/Logout clicked). Zero code modified. **Zero PII included** — all personal values, tokens, cookies, UIDs, names, emails, phones, grades, and IDs are replaced with `<PLACEHOLDER>` markers.  
**Date:** 2026-12-27

---

## 1. Executive Summary & Key Discoveries

- **Total visible navigation items mapped:** 70+ sidebar links (up to 3 levels deep), 6 top-bar/user actions, 6 `StudentHome.aspx` quick-link tiles, 8 external E-Library SSO links, and footer links.
- **Data-loading distribution across core modules:**
  - **Clean JSON `[WebMethod]` AJAX APIs (fastest, most reliable):**
    - `POST /LandingPage.aspx/ShowLandingPage`
    - `POST /StudentHome.aspx/DisplayPopup`
    - `POST /StudentHome.aspx/DisplaySubjectDetails`
    - `POST /StudentHome.aspx/DisplayAnnouncements` (13 categories + search + pagination)
    - `POST /StudentHome.aspx/DisplayStudentMyMessages`
    - `POST /StudentHome.aspx/CUBITMessages`
    - `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetReport` (full structured attendance JSON!)
    - `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetFullReport` (date-wise lecture log JSON inside C# `Task<string>` wrapper!)
    - `POST /frmStudentWinningCampAttendanceSummary.aspx/GetReport`
    - `POST /frmStudentHostelMessEntry.aspx/GetBarcode` (live 5-second rotating mess meal barcode!)
  - **ASP.NET UpdatePanel Partial AJAX (`X-MicrosoftAjax: Delta=true`):**
    - `POST /frmStudentMarksView.aspx` (session switcher `ddlCAndPSession` updating `#accordion`!)
  - **Pure Server-Side Rendered (SSR) HTML / Full `__doPostBack`:**
    - `frmStudentProfile.aspx`, `frmMyTimeTable.aspx`, `frmWinningCampMyTimetable.aspx`, `frmMyCourse.aspx`, `result.aspx`, `frmStudentDatesheet.aspx`, `frmAccountsStudentReceiptList.aspx`, `frmStudenHostelDetails.aspx`, `frmStudentHostelLeave.aspx`, `frmStudentApplyDutyLeave.aspx`, `frmDLLMOOCCoordinatorList.aspx`, `frmTransportDetails.aspx`, `frmStudentReappearMarksView.aspx`, `frmStudentPracticleDateSheet.aspx`, `frmAMCATStudentResult.aspx`.
  - **Telerik `RadFileExplorer` / `RadTabStrip` controls:**
    - `frmAccountStudentDetails.aspx`, `frmResourceLibrary.aspx`, `frmLibraryRepository.aspx`, `frmImportantlink.aspx`.
  - **Broken / role-gated endpoints on CUIMS itself:**
    - `FrmStudentFormsDetails.aspx` leaks a disabled SQL login error string server-side.
    - `frmStudentEventAttendance.aspx` and `frmTakeTest.aspx` are role-gated for this student.
    - Master-page template emits stray `404` requests to `/StaffHome.aspx/CheckBirthDayAnniversary`, `/StaffHome.aspx/DisplayNotificationsMessagesCount`, `/StaffHome.aspx/CaptureEmailClick`, and `/StudentHome.aspx/DisplayEvents`.
    - `GET https://uimsapi.cuchd.in/api/homepage/StudentMentorDetailView?StudentId=<ID>` returns stub `["value1","value2"]` (real mentor card is SSR inside `StudentHome.aspx` and `frmStudentProfile.aspx`).

### Why Previous Guessed Routes Hit `/error.html`
`/error.html` renders `<title>UIMS Error</title>` / `"Whoops, Something broke! We're sorry, but it appears the website address you entered was incorrect."`

| Previously Guessed URL | Sprint 1 HTTP Result | Crawl Verification | Root Cause / Real URL |
| --- | --- | --- | --- |
| `/frmStudentCourseWiseAttendanceSummary.aspx` | `200 -> /error.html` | **Requires `?type=`** | Regular: `?type=etgkYfqBdH1fSfc255iYGw==` · Winter: `?type=oWDaGIEioz7J86XGgqG4pg==` |
| `/comprehensive_stud_report.aspx` | `404` | **404** | Does not exist; detailed logs come from `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetFullReport` |
| `/frmStudentMedicalLeaveApply.aspx` | `200 -> /error.html` | **Redirects to `/error.html`** | Not active/available for this role |
| `/frmStudentGeneralLeaveApply.aspx` | `200 -> /error.html` | **Redirects to `/error.html`** | Not active/available for this role (use `/frmStudentHostelLeave.aspx` for hostel day/night-out) |
| `/frmStudentDatesheet.aspx` | `200 -> /error.html` | `200 OK` in browser | Likely requires visiting `StudentHome.aspx` first (or `Referer`) during session init; Sprint 1 hit it before `StudentHome.aspx` |
| `/frmMyCourse.aspx` | `200 -> /error.html` | `200 OK` in browser | Same session-navigation / `Referer` hypothesis |
| `/frmAccountStudentDetails.aspx` | `200 -> /error.html` | `200 OK` in browser | Same hypothesis |
| `/frmAccountsStudentReceiptList.aspx` | `200 -> /error.html` | `200 OK` in browser | Same hypothesis |
| `/frmStudenHostelDetails.aspx` | `200 -> /error.html` | `200 OK` in browser (exact spelling `Studen`) | Same hypothesis |
| `/frmStudentApplyDutyLeave.aspx` | `200 -> /error.html` | `200 OK` in browser (~13s SSR load) | Same hypothesis |
| `/frmDLLMOOCCoordinatorList.aspx` | `200 -> /error.html` | `200 OK` in browser | Same hypothesis |

> **Critical Navigation Hypothesis to Verify in Sprint 2A:** Sprint 1's live client jumped directly from `POST /Login.aspx` -> `LandingPage.aspx` -> `frmStudentProfile.aspx` and fetched `StudentHome.aspx` last (Step 11), without sending `Referer: https://students.cuchd.in/StudentHome.aspx`. Visiting `LandingPage.aspx` -> `StudentHome.aspx` FIRST (and sending `Referer: https://students.cuchd.in/StudentHome.aspx`) should be tested on all 7 URLs that returned `200 OK` in the browser.

> **Critical Session Gotcha:** `GET https://students.cuchd.in/Login.aspx` sends `Set-Cookie: ASP.NET_SessionId=; path=/` (clearing the session ID!). **Never** GET `/Login.aspx` when checking session validity.

> **Security Warning (Exam Portal SSO Links):** Online-CBT venue links on `frmStudentDatesheet.aspx` (`https://amcatglobal.aspiringminds.com/?data=<BASE64_JSON>`) embed base64-encoded auto-login credentials (`partnerId`, `authkey`, `username`, `password`, `isAutologin`). CU Pulse must **never** persist, log, or expose raw query strings of Online-CBT URLs.

---

## 2. Complete CUIMS Sitemap Tree

Status tags: `[OK]` accessible read-only · `[EMPTY]` accessible, empty state on test account · `[EXT]` external/SSO · `[SKIP]` write-only/form/test skipped · `[GATE]` role-gated/broken · `[DEAD]` `javascript:void(0);` placeholder

### Top Header Bar & User Dropdown
- Logo / Home icon -> `/StudentHome.aspx` `[OK]`
- Search & Bookmark input (client-side menu filter)
- Right utility icons: Bell (Notifications), Book, Home (`/StudentHome.aspx`), Gear (Settings — unopened)
- User Avatar dropdown:
  - `My Profile` -> `/frmStudentProfile.aspx` `[OK]`
  - `Log out` `[SKIP]`

### Dashboard Quick-Link Tiles (`StudentHome.aspx`)
- `Important Links` -> `/frmImportantlink.aspx` `[OK]`
- `Student Facilitation` -> `https://www.cuchd.in/online-request/` `[EXT]`
- `Anti Ragging` -> `__doPostBack('ctl00$lbtnAntiRagging','')` `[OK]` (download/postback)
- `CU LMS` -> `__doPostBack('ctl00$lbtnLMSSSO','')` `[EXT]` (SSO postback)
- `My University Email` -> toggles `#divUniEmail` inline panel `[OK]`
- `Download Virtual ID Card` -> `__doPostBack('ctl00$ContentPlaceHolder1$lbtnDownloadIdCard','')` `[OK]` (PDF postback)

### Footer
- `Report a Bug` -> `/bugreport.aspx`
- Support: `1800 257 1800` · `studentcare@cumail.in`

### Sidebar Navigation Tree (Level 1 -> Level 3)
*(Static route-mode `?type=` values are preserved; personal SSO `?id=` tokens are scrubbed to `<TOKEN>`.)*

- **Academics**
  - Department of Life Long (DLL) -> `javascript:void(0);` `[DEAD]`
  - **Internship** -> **Credited Internship** -> Student Internship -> `/frmStudentInternship.aspx`
  - My Attendance -> `/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==` `[OK]`
  - My Attendance ACP/Winning Camp -> `/frmStudentWinningCampAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==` `[OK]`
  - My Attendance Winter Session -> `/frmStudentCourseWiseAttendanceSummary.aspx?type=oWDaGIEioz7J86XGgqG4pg==` `[OK]`
  - My Courses and Lecture Plan -> `/frmMyCourse.aspx` `[OK]`
  - My Time Table -> `/frmMyTimeTable.aspx` `[OK]`
  - My Time Table ACP/Winning Camp -> `/frmWinningCampMyTimetable.aspx` `[OK]`
  - **Project**
    - Project Dashboard for Student -> `/frmStudentProjectPolling.aspx` `[OK]`
    - Project Request -> `/frmProjectProposalFromStudent.aspx` `[SKIP]`
  - Resource Library -> `/frmResourceLibrary.aspx` `[EMPTY]`
  - **Social Internship**
    - Model Selection & Activity Upload -> `/frmStudentSocialInternshipEntry.aspx` `[SKIP]`
    - Model Selection Part 2 & Activity Upload -> `/frmStudentSocialInternshipEntryPart2.aspx` `[SKIP]`
    - Weekly Reflection Report -> `/frmStudentDailyDiary.aspx` `[SKIP]`
  - Student Event Attendance Portal -> `/frmStudentEventAttendance.aspx` `[GATE]`
- **Accounts**
  - Accounts Reciept `[sic]` -> `/frmAccountsStudentReceiptList.aspx` `[OK]`
  - Accounts Statement / Fee Payment -> `/frmAccountStudentDetails.aspx` `[OK]` (read-only view; Pay skipped)
  - Fee Submission Appointment -> `/frmFeeSubmissionAppointment.aspx` `[SKIP]`
- **Administration**
  - Admission Referral -> `/frmAdmissionReferralByStudent.aspx` `[SKIP]`
  - **Centre for Global Education (CGE)**
    - ISTP -> `/frmCentreForGlobalEducationCGE_ISTP.aspx`
    - ITP -> `/frmCentreForGlobalEducationCGE_ITP.aspx`
    - SEP -> `/frmCentreForGlobalEducationCGE_SEP.aspx`
  - Complaint Against Harassment -> `/frmStudentComplaintAgainstHarassment.aspx` `[SKIP]`
  - Document Upload -> `/frmStudentAdmissionDocumentsUpload.aspx` `[SKIP]`
  - Golf Cart Feedback -> `/frmGolfCartFeedback.aspx` `[SKIP]`
  - International Student Application Form -> `/frmInternationalStudentBasicInformation.aspx` `[SKIP]`
  - University Medical Insurance -> `/frmUploadInternationalStudentMedicalInsurance.aspx` `[SKIP]`
- Apply for Loan Documents -> `/frmLoanLetterApplication.aspx` `[SKIP]`
- Apply for NOC -> `/frmStudentNoc.aspx` `[SKIP]`
- Apply Internship NOC -> `/frmStudentInternshipNOC.aspx` `[SKIP]`
- **Centre For Student Wellbeing (CSW)**
  - 1. About -> `/frmCSWAbout.aspx`
  - 2. Self Assessments -> `/frmCSWSelfAssessments.aspx`
  - Mentoring -> `/frmMentee.aspx` `[OK]`
- Counseling Therapy Clinic Registration -> `/frmAppCounsellingTherapyClinicRegistration.aspx` `[SKIP]`
- **DCPD**
  - Career Options by DCPD -> `/frmCareerOptionOther.aspx?Type=KsCwAaQf22Cf2Lp5mhDyKQ==`
  - DCPD Assessments -> `/frmresources.aspx?type=MTCeLUmQ/qpjfqBwFS4n9BW0msfneI1/i8aek/rO2to=`
  - DCPD Competitive Exams -> `/frmresources.aspx?type=5RJ7wXknFLKl7IZ/8Vw7qZ/fTCTSNureUGzYXlB2x3w=`
  - DCPD Content -> `/frmresources.aspx?type=7CeB0tKGeZMO77H/Whh39g==`
  - DCPD Events -> `/frmresources.aspx?type=MfNZ4IkjlJH4XS1qjxScXw==`
  - DCPD Magazines -> `/frmresources.aspx?type=tX9ykx0jRN8IbwDQFo5xLA==`
  - DCPD Policies -> `/frmresources.aspx?type=T+oy+4OzdIM/7kXE3Xg3JQ==`
  - **Evening CUCAT**
    - Mock Test -> `/frmMockTestNew.aspx` `[SKIP]`
    - View Question Solution -> `/frmStuQuestionSolution.aspx`
- DLL MOOC Coordinator List -> `/frmDLLMOOCCoordinatorList.aspx` `[OK]`
- **E Library** *(all external SSO via `/frmOpenAuthentication.aspx?id=<TOKEN>`)* `[EXT]`
  - EBSCO eBook Academic Collection · EBSCO Management Collection · EBSCOhost E-Journal Access (Art & Architecture) · IEEE · J-Gate (Science & Technology) · J-Gate (Soc. Science and Humanities) · Publication Finder and Open Athens · Web of Science
- **Examination**
  - Examaination Form Details `[sic]` -> `/FrmStudentFormsDetails.aspx` `[GATE]` (SQL error)
  - My Date Sheet -> `/frmStudentDatesheet.aspx` `[OK]`
  - **Raise Query** -> Student Query Master -> `/StudentQueryMaster.aspx` `[OK]`
  - **Result** -> Result (Regular) -> `/result.aspx` `[OK]`
  - Student AMCAT Result -> `/frmAMCATStudentResult.aspx?type=6kjkaB6U01jsNZdSPYT2YA==` `[EMPTY]`
  - **Student Marks View**
    - Student Marks View Reappear -> `/frmStudentReappearMarksView.aspx` `[EMPTY]`
    - Student Marks View Regular -> `/frmStudentMarksView.aspx` `[OK]`
  - Student Practical Date Sheet -> `/frmStudentPracticleDateSheet.aspx` `[EMPTY]`
  - Student Technical Result -> `/frmAMCATStudentResult.aspx?type=S4w6En2dn/RLwsoo51Osyw==` `[EMPTY]`
- **Hostel**
  - Details -> `/frmStudenHostelDetails.aspx` `[OK]` *(typo `Studen` is canonical)*
  - Hostel Refund Policy -> `/frmHostelPolicies.aspx`
  - My Mess Meal Code -> `/frmStudentHostelMessEntry.aspx` `[OK]`
- Hostel Leave -> `/frmStudentHostelLeave.aspx` `[OK]` (read history + write form)
- Internships View/Apply -> `/frmInternshipStudentView.aspx` `[OK]`
- **Library** *(no issued-books/fines page exists for this student)*
  - CU E-Repository -> `/frmLibraryRepository.aspx` `[OK]`
  - Library Discussion Room Booking -> `/frmlibraryDiscussionRoomBooking.aspx` `[OK]` (write skipped)
- My Profile -> `/frmStudentProfile.aspx` `[OK]`
- My Research Profile -> `/frmStudentResearchProfile.aspx` `[GATE]` (bank/cheque upload gate)
- Online Test -> `/frmTakeTest.aspx` `[GATE]`
- Ph.D Research & Supervision -> `javascript:void(0);` `[DEAD]`
- **Student Leave Application**
  - Duty Leave -> `/frmStudentApplyDutyLeave.aspx` `[OK]` (~13s load)
- Student Placement -> `javascript:void(0);` `[DEAD]`
- **Student Relation Management System**
  - Activities/Events -> `javascript:void(0);` `[DEAD]`
  - Clubs & Societies -> `javascript:void(0);` `[DEAD]`
  - Event Review -> `/frmStudentEventReview.aspx` `[SKIP]`
  - Online Student Care Center Requests -> `/frmSWCRequest.aspx` `[OK]` (OTP/submit skipped)
  - Talent Search Program -> `/frmTalentSearchProgram.aspx` `[SKIP]`
- TPP UILAH -> `javascript:void(0);` `[DEAD]`
- **Transport**
  - Details -> `/frmTransportDetails.aspx` `[EMPTY]`
  - **E-Mobility Service** -> Student Buggie Consent Form -> `/frmStudentBuggiesConsent.aspx` `[SKIP]`
  - Transport Consent -> `/frmStudentTransportConsent.aspx` `[SKIP]` *(rendered twice in sidebar)*
- **UCMC** -> **Competitive Exams Career Options** -> Judicial Services Preparation -> `/frmresources.aspx?type=3MjtO9wiGLhI6em0bw+XikP5Cb/RMH/7S57lk08Obqs=`

---

## 3. Deep Technical Blueprint per Module

### 3.1 Landing Gate (`LandingPage.aspx`) & Dashboard (`StudentHome.aspx`)
- **Landing Gate:** `POST /Login.aspx?identifier1=<TOKEN>&identifier2=<TOKEN>` -> `302` -> `GET /LandingPage.aspx` (`200`). Calls `POST /LandingPage.aspx/ShowLandingPage` (`{}`) -> `{"d":"<HTML_ADS>@@<COUNT>@@StudentHome.aspx"}`. Submitting `bntNavigate` posts `./LandingPage.aspx` -> `302` -> `GET /StudentHome.aspx`.
- **Dashboard WebMethods (`POST`, `Content-Type: application/json; charset=UTF-8`, `X-Requested-With: XMLHttpRequest`):**
  1. `POST /StudentHome.aspx/DisplayPopup` | `{}` -> `{"d":"<COUNT>---PopUpMessageCount---<HTML_WITH_divMessagePopUp>"}`
  2. `POST /StudentHome.aspx/DisplaySubjectDetails` | `{}` -> `{"d":"<HTML_WITH_div_subjectdetails>"}` (`table.table.table-bordered`, cols `Subject`, `Sem.`, `%`; empty state `#ctl02_div_empty_subjects`)
  3. `POST /StudentHome.aspx/DisplayAnnouncements` | `{Category:'ALL',PageNumber:'1',FilterText:''}` -> `{"d":"--IsNewAnnouncement--<FLAG>--IsNewAnnouncement--<HTML_WITH_div_Announcements>"}`
     - `#ddlAnnouncementsMenu` options (13): `ALL`, `Academics`, `Accounts`, `Administrative`, `Cultural`, `Examination`, `Intl. Relations`, `Placement`, `PolyTechnic`, `Registrar Office`, `Sports`, `Student Affairs`, `UCRD`.
  4. `POST /StudentHome.aspx/DisplayStudentMyMessages` | `{}` -> `{"d":"<COUNT>----StudentMyMessages----<HTML_WITH_divStudentMyMessages>----StudentMyMessages----<FLAG>"}` (tabs: `Leave Message`, `Other Message`).
  5. `POST /StudentHome.aspx/CUBITMessages` | `{Type:'c'}` -> `{"d":"<INT>@@<INT>"}`
- **Other DOM elements in `StudentHome.aspx`:** Query counter table (`Total`, `Closed`, `Open` via `hlTotal`/`hlClose`/`hlOpen`), inline Mentor card, embedded modal survey forms (`wucFreshmenAdmissionSurvey`, `wucHostelGymFeedback`, `wucAdmissionReferral`, `wucStudentPendingEligibility` — ignore during notice parsing!).

### 3.2 Student Profile (`frmStudentProfile.aspx`)
- **Mode:** Pure SSR HTML.
- **Photo:** Inline base64 `data:image/png;base64,...` on `#ContentPlaceHolder1_imgStu` (no external photo URL).
- **Verified Span IDs (from local capture):**
  - `#ContentPlaceHolder1_lblName`, `#ContentPlaceHolder1_lblFathername`, `#ContentPlaceHolder1_lblMothername`, `#ContentPlaceHolder1_lblDob`, `#ContentPlaceHolder1_lblBloodGroup`, `#ContentPlaceHolder1_lblProgramCode`
  - Mentor spans: `#ContentPlaceHolder1_gvStudentMentor_lblMentorName_0`, `..._lblMentorId_0`, `..._lblMentorDepartment_0`, `..._lblMentorDesignation_0`
  - Contacts spans: `#ContentPlaceHolder1_gvStudentContacts_lblMobile_0`/`_1`, `..._lblemailid_0`/`_1`
- **Verified Tables (0-based cols):**
  - `#ContentPlaceHolder1_gvStudentQualification` (`grdStyle table table-bordered`): `[0] Qualification`, `[1] Stream`, `[2] Collage School Institute`, `[3] University Board`, `[4] Passign Year`, `[5] Percent Marks`, `[6] Remarks`
  - `#ContentPlaceHolder1_gvStudentContacts`: `[0] Contact Type`, `[1] Residence`, `[2] Office`, `[3] Mobile`, `[4] EmailId`
  - `#ContentPlaceHolder1_gvStudentMentor`: `[0] Mentor Name`, `[1] MentorId`, `[2] Mentor Department`, `[3] Mentor Designation`

### 3.3 Attendance Summary & Date-Wise Lecture Log
- **URLs:**
  - Regular: `/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==`
  - Winter Session: `/frmStudentCourseWiseAttendanceSummary.aspx?type=oWDaGIEioz7J86XGgqG4pg==`
  - ACP / Winning Camp: `/frmStudentWinningCampAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==`
- **Controls:** `#ddlSession` (`CurrentSession`, e.g., `26272`; Winter `26274`), `#drpfilter` (`Till Date(All days)`, `Date Wise`), `#txtfromdate`, `#txttodate`, `#hfdbSelSes`, `#lbtype`, Highcharts container `#container`.
- **Clean JSON API #1 — Summary:**
  - `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetReport`
  - Request JSON: `{"UID":"<ENCRYPTED_UID>","Session":"<SESSION_CODE>"}`
  - Response: `{"d":"<JSON_ARRAY_STRING>"}`
  - Row schema keys: `UId`, `Code`, `Title`, `DutyLeave`, `DutyLeave_N_P`, `DutyLeave_ADL`, `DutyLeave_Others`, `MedicalLeave`, `EncryptCode`, `Lec_Attd`, `Lec_Delv`, `Lec_Perc`, `name`, `Prac_Attd`, `Prac_Delv`, `Prac_Perc`, `Trl_Attd`, `Trl_Delv`, `Trl_Perc`, `Semester`, `StudentId`, `Total_Attd`, `Total_Delv`, `Total_Perc`, `colorcode` (`Green`/`Red`), `TotalPercentage`, `EligibilityDelivered`, `EligibilityPercentage`, `EligibilityAttended`
- **Fallback HTML Table `#SortTable` cols (0..11):** `[0] Course Code`, `[1] Title`, `[2] Total Delv.`, `[3] Total Attd.`, `[4] IDL`, `[5] ADL`, `[6] VDL`, `[7] Medical Leave`, `[8] Eligible Delivered`, `[9] Eligible Attended`, `[10] Eligible Percentage`, `[11] View Attendance` (`button[value='View'][chk='<EncryptCode>'][onclick='getdata(this)']`).
- **Clean JSON API #2 — Detailed Lecture History:**
  - `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetFullReport`
  - Request JSON: `{"course":"<ENCRYPTED_COURSE_CODE>","UID":"<ENCRYPTED_UID>","fromDate":"0","toDate":"0","type":"All","Session":"<SESSION_CODE>"}`
  - **Quirk:** Returns serialized C# `Task<string>`: `{"d":{"Result":"<JSON_ARRAY_STRING>","Id":<INT>,"Exception":null,"Status":5,"IsCanceled":false,"IsCompleted":true,"IsFaulted":false}}`.
  - Row schema keys: `AttDate`, `AttendanceType` (`L` / `P` / else `Tutorial`), `Timing`, `AttendanceCode` (`A`=Absent, else Present), `Section`, `StudentGroup`, `StuDate`, `Scode`, `feedbacktext`.
  - Modal table `#fullreport` cols (0..7): `[0] SrNo`, `[1] Date`, `[2] Type`, `[3] Time`, `[4] Attendance`, `[5] Section`, `[6] Group`, `[7] Marked By`.

### 3.4 Timetables (`frmMyTimeTable.aspx` & `frmWinningCampMyTimetable.aspx`)
- **Mode:** Pure SSR HTML.
- **Verified Tables (from local capture):**
  - `#grdMain` (`table table-bordered table-hover`, 8 rows): `[0] Timing`, `[1] Mon`, `[2] Tue`, `[3] Wed`, `[4] Thu`, `[5] Fri`, `[6] Sat`, `[7] Sun`.
  - `#ContentPlaceHolder1_grdCourseDetail`: `[0] Course Code`, `[1] Title`.
- **Time-slot format:** Inconsistent leading zero on afternoon slots (`09:30 - 10:20 AM`, ..., `12:00 - 12:50 PM`, lunch gap, `1:40 - 2:30 PM`, `2:30 - 3:20 PM`, `3:20 - 4:10 PM`).
- **Cell format:** `<COURSE_CODE>:<L|P|T>::GP-<All|A|B>: By <FACULTY_NAME>(<EMP_CODE>) at <ROOM_BLOCK>`.
- **Extras:** Text-to-Speech Voice Assistant (`assets/js/student/TextToSpeech.js`, `#languageSelect`) and hidden `"Session Link"` modal.

### 3.5 Courses & Lecture Plans (`frmMyCourse.aspx`)
- **Mode:** SSR `GridView` `gvMyCourses` + SSRS `Reserved.ReportViewerWebControl.axd`.
- **Columns (0..4):** `[0] Course Code`, `[1] Course Name`, `[2] Section`, `[3] Type` (`Theory` / `Theory/Practical` / `Practical`), `[4] Lecture Plan` (`__doPostBack('ctl00$ContentPlaceHolder1$gvMyCourses$ctl<XX>$btnDownloadLP','')` or `"-"`).

### 3.6 Marks View (`frmStudentMarksView.aspx` & `frmStudentReappearMarksView.aspx`)
- **Mode:** ASP.NET UpdatePanel Delta AJAX (`X-MicrosoftAjax: Delta=true`).
- **Verified Controls (from local capture):**
  - Wrapper: `#ContentPlaceHolder1_wucStudentMarksView_UP1`
  - Session dropdown: `#ContentPlaceHolder1_wucStudentMarksView_ddlCAndPSession` (`name=ctl00$ContentPlaceHolder1$wucStudentMarksView$ddlCAndPSession`, 3 options: `CurrentSession-26272`, `PreviousSession-26271`, `WinterSession-26274`).
  - **Initial GET empty state:** `table.table.table-borderd` (`"No Record Found till date."`) — explains why Sprint 1 saw `parsedCount: 0` on initial HTML!
- **Postback fetch:** `POST /frmStudentMarksView.aspx` with `X-MicrosoftAjax: Delta=true`, `ctl00$ScriptManager1=...UP1|...ddlCAndPSession`, `__EVENTTARGET=ctl00$ContentPlaceHolder1$wucStudentMarksView$ddlCAndPSession`.
- **Accordion structure (`#accordion`):** `repAccordian$ctl<XX>$MyVal` (`<h3><COURSE_NAME> (<COURSE_CODE>)</h3><div><table>`).
- **Columns (0..2):** `[0] Exam Description`, `[1] Max. Marks`, `[2] Marks Obtd.` (e.g., `Attendance Marks`, `Assignment/PBL`, `Class Activity`, `MST-1 Hybrid`, `MST-2 Hybrid`, `Practical assessment-1/2`).
- **Reappear:** `/frmStudentReappearMarksView.aspx` (dropdown `26272`/`26271` + `"Show Marks"` button).

### 3.7 Results / Grade Card (`result.aspx`)
- **Mode:** Pure SSR with full-page `__doPostBack` on `#ContentPlaceHolder1_wucResult1_ddlResultType`.
- **Filters:** `Result Type` (`Final`, `Session`). Selecting `Session` reveals **33 session options** (`May-2020` through `Aug-2026(YB)`, including `(I)` Improvement) and `Category` (`Summer`, `SummerReAppearSpecialChance`, `OnlineDistanceLearning`).
- **Verified DOM (from local capture):** `#ContentPlaceHolder1_wucResult1_dlResult` (2 rows — newest semester first!).
- **Inline photo:** `data:image/jpg;base64,...`.
- **Per-semester table:** Header `Semester : <N>` · `SGPA : <X.XX>`, cols (0..3): `[0] Subject Code`, `[1] Subject Name`, `[2] Credits`, `[3] Grade` (letter grade or `Qualified`).
- **Ignore broken side-calls:** `POST /TestDatetime.aspx/BindUserDetails` (`500`) and external `https://l2.io/ip.js`.

### 3.8 Exams & Date Sheet (`frmStudentDatesheet.aspx`)
- **Filter:** `Date Sheet Type` (`Final`).
- **Columns (0..11):** `[0] Exam Type`, `[1] datesheettype`, `[2] Course code`, `[3] Course Name`, `[4] SlotNo`, `[5] UID`, `[6] New SlotNo`, `[7] Exam Date` (`DD MMM YYYY`), `[8] Exam Timing` (`HH:mm`), `[9] Exam Venue` (strip query tokens if `Online-CBT`!), `[10] Mode OF Exam` (`Offline` / `Online-CBT`), `[11] Error Reporting`.
- **Other exam routes:** `/frmStudentPracticleDateSheet.aspx` (empty), `/frmAMCATStudentResult.aspx?type=...` (empty), `/FrmStudentFormsDetails.aspx` (broken SQL error), `/frmTakeTest.aspx` (unauthorized).

### 3.9 Accounts & Fees (`frmAccountStudentDetails.aspx`, `frmAccountsStudentReceiptList.aspx`)
- **Details:** Telerik `RadTabStrip`/`RadPageView` (`#ContentPlaceHolder1_wucStudentAccountDetails_RadPageView1`), tabs: `Student Account Balance Sheet`, `Online Fee Payment History` (also pulls GrayQuest EMI SDK — never invoke Pay flows).
- **Receipts:** `GridView` `gvAccountStudentReceiptList`, cols (0..3): `[0] Financial Year` (`YYYY-YYYY`), `[1] Receipt No` (`UIE-<NUM>`), `[2] Receipt Date` (`DD MMM YYYY`), `[3] Download` (`__doPostBack('ctl00$ContentPlaceHolder1$wucStudentAccountReceipt$gvAccountStudentReceiptList$ctl<XX>$lnkDownloadReceiptNo','')`).

### 3.10 Hostel, Live Mess Barcode & Transport
- **Hostel Details (`/frmStudenHostelDetails.aspx`):** Fields `Hostel Status`, `Seater`, `Hostel Name`, `Room No`, `Hostel Reporting Status`. (No warden/mess timings here.)
- **Live Mess Meal Code (`/frmStudentHostelMessEntry.aspx`):**
  - Polls **`POST /frmStudentHostelMessEntry.aspx/GetBarcode`** (`Content-Length: 0`, JSON) every 5s -> `{"d":{"code":"<ENCRYPTED_TOKEN>","ts":<OLE_FLOAT>,"validSeconds":12,"sessionExpired":false}}`.
  - Image endpoint: **`GET /Barcode.ashx?code=<URLENCODED_TOKEN>&t=<EPOCH_MS>`** (`200`).
- **Hostel Leave (`/frmStudentHostelLeave.aspx`):** Read-only `Previous Leave` table cols (0..5): `[0] Applied on`, `[1] Name`, `[2] Type`, `[3] Purpose`, `[4] Remarks`, `[5] Action`.
- **Transport (`/frmTransportDetails.aspx`):** Empty state for non-transport students.

### 3.11 Duty Leave, Library, MOOCs, Mentoring, Internships, Projects & Support
- **Duty Leave (`/frmStudentApplyDutyLeave.aspx`):** Very slow (~13s SSR due to 2,000+ `<option>` events since 2023). Contains `Explore Activities` cards alongside form.
- **MOOC Coordinators (`/frmDLLMOOCCoordinatorList.aspx`):** Table cols (0..6): `[0] Institute Name`, `[1] Program Name`, `[2] Facutly Coordinator Name`, `[3] Email id`, `[4] Phone number`, `[5] Room No (Seating)`, `[6] Block (Seating)`.
- **File Explorers (`RadFileExplorer1`):** `/frmResourceLibrary.aspx`, `/frmLibraryRepository.aspx` (14 dept folders), `/frmImportantlink.aspx` (`Student_Handbook_2026-27.pdf`, policies, scholarship forms).
- **Discussion Room Booking (`/frmlibraryDiscussionRoomBooking.aspx`):** Tabs `Booking`, `Pending Booking Request` (Rooms 1–4, 30m–4h, 4–8 participants).
- **Internships (`/frmInternshipStudentView.aspx`), Projects (`/frmStudentProjectPolling.aspx`), Mentoring/CV (`/frmMentee.aspx`), Queries (`/StudentQueryMaster.aspx`), SWC (`/frmSWCRequest.aspx`):** All accessible read-only.

---

## 4. Hidden / High-Value CUIMS Features Not Yet in CU Pulse

1. **Live Rotating Mess Meal Barcode** (`GetBarcode` + `Barcode.ashx`, 12s validity) — instant daily-use killer feature for hostelers.
2. **Date-Wise Lecture Log via Clean JSON** (`GetFullReport`) — unlocks true per-lecture timeline dots, real "marked by", and exact `L`/`P`/`T` breakdown (replacing the 404 `comprehensive_stud_report.aspx`).
3. **Winter Session & ACP / Winning Camp Attendance & Timetables** — dedicated `?type=` mode + Saturday remedial timetable.
4. **Multi-Session Historical Results** (`result.aspx` -> `Session` mode) — 33 sessions (`May-2020`..`Aug-2026(YB)`), Improvement `(I)`, special chances, ODL.
5. **Explore Campus Activities Feed** (`frmStudentApplyDutyLeave.aspx`) — searchable events calendar & internal/external filter.
6. **Important Links & 14-Department E-Repository** (`Student_Handbook_2026-27.pdf`, policies, scholarship forms, department resources).
7. **Library Discussion Room Booking status**, **Profile Building / Mentoring / CV Builder (`frmMentee.aspx`)**, **Project Dashboard & Rubrics PDFs**, **Internships Offered / My Internships**, **Hostel Leave History**, **Academic Query Status (`StudentQueryMaster.aspx`)**, **DCPD Resource Hub**, **Virtual ID Card PDF download**, **CU LMS SSO**, and **E-Library SSO**.

---

## 5. Authentication, Session & CAPTCHA Blueprint

### Multi-Step Login Flow
1. `GET /Login.aspx` -> `200 OK` (`Microsoft-IIS/10.0`, ASP.NET 4.0.30319). Clears `ASP.NET_SessionId` (`Set-Cookie: ASP.NET_SessionId=; path=/`). **No CAPTCHA on Step 1.**
2. `POST /Login.aspx` with hidden `__VIEWSTATE` fields + UID textbox + `NEXT` -> `302` -> `GET /Login.aspx?identifier1=<TOKEN>&identifier2=<TOKEN>`.
3. Step 2 DOM (`debug_captures/step2_password.html`):
   - Password input: `<input name="txtLoginPassword" type="password" maxlength="15" id="txtLoginPassword" onkeypress="return blockSpecialChar(event)" />`
   - CAPTCHA input: `<input name="txtcaptcha" type="text" maxlength="6" id="txtcaptcha" />`
   - CAPTCHA image: `<img id="imgCaptcha" src="GenerateCaptcha.aspx?<TICKS>" />`
   - **Reload button:** `<a id="lnkupCaptcha" href="javascript:__doPostBack('lnkupCaptcha','')">` (server postback refreshes `<img src="GenerateCaptcha.aspx?<NEW_TICKS>">`, not just a client JS URL swap!).
   - Submit: `<input type="submit" name="btnLogin" ... />` (`LoginStep2` validation group).
4. `POST /Login.aspx?identifier1=<TOKEN>&identifier2=<TOKEN>` -> `302` -> `GET /LandingPage.aspx` -> `bntNavigate` POST -> `302` -> `GET /StudentHome.aspx`.

### Cookie Metadata (Names & Attributes Only — Zero Values)
- **Portal cookies:**
  - `ASP.NET_SessionId`: cleared on `GET /Login.aspx` (`Path=/`; no `Domain`, `HttpOnly`, `Secure`, `SameSite`, or `Expires`/`Max-Age` flags on the clearing header).
  - `UIMSLoginCookie<MM/DD/YYYY>`: rolling daily cookies observed across 3 consecutive dates (`12/25/2026`, `12/26/2026`, `12/27/2026`). Names contain `/`, requiring `LenientCookieJar`.
- **Third-party analytics cookies (not required by CU Pulse):** `_ga`, `_gcl_au`, `__obref`, `_fbp`, `_uetvid`, `_hjSessionUser_*`, `_ga_*`.

### CAPTCHA Technical Analysis (for Sprint 2B Offline OCR)
*(Measured directly from `debug_captures/captcha_1.png`, 2,535 bytes.)*
- **Actual format:** **JPEG (`JFIF`, magic `FF D8 FF E0`), NOT PNG** — update capture extension/magic check to accept JPEG!
- **Dimensions & mode:** **`100 × 30` RGB** (3,000 total pixels, 1,486 unique RGB values due to JPEG compression).
- **Clean luminance separation:**
  - `Luma [0..39]` (dark character ink): **229 px (7.6%)**
  - `Luma [40..159]` (empty transition gap!): **60 px (2.0% total)**
  - `Luma [160..199]` (grid/noise lines): **493 px (16.4%)**
  - `Luma [200..255]` (white/cream background): **2,218 px (73.9%)**
- **Input rules:** `maxlength="6"` on `#txtcaptcha` (note actual live image appears shorter — test 4–6 chars across multiple reload samples before hardcoding length!).
- **Recommended Sprint 2B OCR preprocessing:** Grayscale luminance threshold at **`luma < 110`** (middle of the wide empty gap `[40..159]`) isolates ~100% of character strokes and completely strips both the `160..199` grid and `200..255` background. Capture 15–20 live reload samples via `lnkupCaptcha` postback in Sprint 2B to measure exact character count, charset, kerning, and rotation before choosing template matching vs. compact ONNX/TFLite CNN.

---

## 6. Local Archive Index

- **`debug_captures/` (git-ignored, verified untouched in `git status`):**
  - Login & landing: `step1_login.html` (26.7 KB), `step2_password.html` (28.4 KB), `captcha_1.png` (2.5 KB JPEG), `step3_home.html` (6.9 KB `LandingPage.aspx`)
  - Full live SSR pages: `profile.html` (185.6 KB), `timetable.html` (113.8 KB), `marks.html` (103.3 KB), `results.html` (159.7 KB), `notices.html` (`StudentHome.aspx`, 236.9 KB)
  - Error / 404 samples: `attendance.html`, `courses.html`, `datesheet.html`, `fees.html`, `fees_receipts.html`, `hostel.html`, `leaves_duty.html`, `leaves_general.html`, `leaves_medical.html`, `moocs.html` (`error.html`, 999 B each), `attendance_full.html` (404, 1.9 KB)
  - Metadata: `summary.json` (5.9 KB)
- **`debug_captures/browser_crawl/INDEX.md`:** Index referencing the browser session recordings (`recording.mp4`, `recording_2.mp4`, `recording_3.mp4` under `C:\Users\Acer\.gemini\antigravity\brain\ecbb8024-3dee-42a2-a327-7dd769f133bd\`). Note: `chrome_devtools/evaluate_script` is blocked by local user policy, so raw DOM files for newly visited browser-only pages could not be dumped from DevTools JS; **Sprint 2A Capture #2** (after fixing `StudentHome.aspx` first + `Referer` + `?type=` + JSON WebMethods) will capture clean raw HTML/JSON for every remaining module directly via the app's debug capture pipeline.
- **Repository cleanliness:** Zero Flutter/Dart/Kotlin files modified during this crawl. `debug_captures/` is confirmed git-ignored. Zero PII appears in this document.
