import 'dart:convert';
import '../models/academic_models.dart';

class PortalHoliday {
  const PortalHoliday({required this.date, required this.name});
  final String date; // yyyy-MM-dd
  final String name;

  factory PortalHoliday.fromJson(Map<String, dynamic> j) => PortalHoliday(
        date: j['date'] as String? ?? '',
        name: j['name'] as String? ?? '',
      );
}

class ExamWindow {
  const ExamWindow({
    required this.name,
    required this.start,
    required this.end,
  });

  final String name;
  final String start;
  final String end;

  factory ExamWindow.fromJson(Map<String, dynamic> j) => ExamWindow(
        name: j['name'] as String? ?? '',
        start: j['start'] as String? ?? '',
        end: j['end'] as String? ?? '',
      );
}

class PacingConfig {
  const PacingConfig({
    this.minDelayMs = 450,
    this.jitterMs = 200,
    this.pageMinDelayMs = 4200,
    this.pageJitterMs = 800,
    this.timeoutSeconds = 25,
    this.maxRetries = 2,
  });

  /// Delay between lightweight JSON `[WebMethod]` / asset requests.
  final int minDelayMs;
  final int jitterMs;
  /// Delay between full `.aspx` HTML page navigations during bulk/all-tab sync.
  final int pageMinDelayMs;
  final int pageJitterMs;
  final int timeoutSeconds;
  final int maxRetries;

  factory PacingConfig.fromJson(Map<String, dynamic> j) {
    final minMs = (j['minDelayMs'] as num?)?.toInt() ?? 450;
    return PacingConfig(
      minDelayMs: minMs,
      jitterMs: (j['jitterMs'] as num?)?.toInt() ?? 200,
      pageMinDelayMs:
          (j['pageMinDelayMs'] as num?)?.toInt() ?? (minMs == 0 ? 0 : 4200),
      pageJitterMs:
          (j['pageJitterMs'] as num?)?.toInt() ?? (minMs == 0 ? 0 : 800),
      timeoutSeconds: (j['timeoutSeconds'] as num?)?.toInt() ?? 25,
      maxRetries: (j['maxRetries'] as num?)?.toInt() ?? 2,
    );
  }
}

class AcademicCalendarConfig {
  const AcademicCalendarConfig({
    this.semesterName = '',
    this.semesterStart = '',
    this.semesterEnd = '',
    this.holidays = const [],
    this.examWindows = const [],
  });

  final String semesterName;
  final String semesterStart;
  final String semesterEnd;
  final List<PortalHoliday> holidays;
  final List<ExamWindow> examWindows;

  Set<String> get holidayDateSet => holidays.map((h) => h.date).toSet();

  factory AcademicCalendarConfig.fromJson(Map<String, dynamic> j) =>
      AcademicCalendarConfig(
        semesterName: j['semesterName'] as String? ?? '',
        semesterStart: j['semesterStart'] as String? ?? '',
        semesterEnd: j['semesterEnd'] as String? ?? '',
        holidays: (j['holidays'] as List<dynamic>? ?? [])
            .map((e) => PortalHoliday.fromJson(e as Map<String, dynamic>))
            .toList(),
        examWindows: (j['examWindows'] as List<dynamic>? ?? [])
            .map((e) => ExamWindow.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Declarative remote-updatable portal bundle (hosted free on Cloudflare Pages / GitHub).
class PortalBundle {
  const PortalBundle({
    required this.bundleVersion,
    required this.portalId,
    required this.baseUrl,
    required this.headers,
    required this.pacing,
    required this.endpoints,
    required this.selectors,
    this.updatedAt = '',
    this.minSupportedAppVersion = '1.0.0',
    this.maintenanceMessage,
    this.ocrEnabled = true,
    this.academicCalendar = const AcademicCalendarConfig(),
    this.messMenu = const [],
    this.messMenuLabel = '',
  });

  final int bundleVersion;
  final String portalId;
  final String baseUrl;
  final String updatedAt;
  final String minSupportedAppVersion;
  final String? maintenanceMessage;
  /// Remote kill-switch to disable offline CAPTCHA auto-OCR if font changes.
  final bool ocrEnabled;
  final Map<String, String> headers;
  final PacingConfig pacing;
  final Map<String, String> endpoints;
  final Map<String, String> selectors;
  final AcademicCalendarConfig academicCalendar;
  final List<DayMessMenu> messMenu;
  final String messMenuLabel;

  String endpoint(String key, String fallback) => endpoints[key] ?? fallback;
  String selector(String key, String fallback) => selectors[key] ?? fallback;

  factory PortalBundle.fromJsonString(String raw) =>
      PortalBundle.fromJson(jsonDecode(raw) as Map<String, dynamic>);

  factory PortalBundle.fromJson(Map<String, dynamic> j) {
    final messObj = j['messMenu'] as Map<String, dynamic>? ?? const {};
    final daysMap = messObj['days'] as Map<String, dynamic>? ?? const {};
    const orderedDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final menuList = <DayMessMenu>[];
    for (final d in orderedDays) {
      final raw = daysMap[d];
      if (raw is Map<String, dynamic>) {
        menuList.add(DayMessMenu.fromJson(d, raw));
      }
    }
    return PortalBundle(
      bundleVersion: (j['bundleVersion'] as num?)?.toInt() ?? 1,
      portalId: j['portalId'] as String? ?? 'cuims_mohali',
      baseUrl: j['baseUrl'] as String? ?? 'https://students.cuchd.in',
      updatedAt: j['updatedAt'] as String? ?? '',
      minSupportedAppVersion: j['minSupportedAppVersion'] as String? ?? '1.0.0',
      maintenanceMessage: j['maintenanceMessage'] as String?,
      ocrEnabled: j['ocrEnabled'] as bool? ?? true,
      headers: (j['headers'] as Map<String, dynamic>? ?? const {})
          .map((k, v) => MapEntry(k, v.toString())),
      pacing: PacingConfig.fromJson(
        j['pacing'] as Map<String, dynamic>? ?? const {},
      ),
      endpoints: (j['endpoints'] as Map<String, dynamic>? ?? const {})
          .map((k, v) => MapEntry(k, v.toString())),
      selectors: (j['selectors'] as Map<String, dynamic>? ?? const {})
          .map((k, v) => MapEntry(k, v.toString())),
      academicCalendar: AcademicCalendarConfig.fromJson(
        j['academicCalendar'] as Map<String, dynamic>? ?? const {},
      ),
      messMenu: menuList,
      messMenuLabel: messObj['updatedLabel'] as String? ?? '',
    );
  }

  /// Safe built-in fallback bundle for CU Mohali.
  factory PortalBundle.cuimsDefault() => const PortalBundle(
        bundleVersion: 6,
        portalId: 'cuims_mohali',
        baseUrl: 'https://students.cuchd.in',
        ocrEnabled: true,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/135.0.0.0 Mobile Safari/537.36',
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7',
          'Accept-Language': 'en-US,en;q=0.9',
          'sec-ch-ua':
              '"Chromium";v="135", "Not-A.Brand";v="8", "Google Chrome";v="135"',
          'sec-ch-ua-mobile': '?1',
          'sec-ch-ua-platform': '"Android"',
        },
        pacing: PacingConfig(),
        endpoints: {
          'login': '/Login.aspx',
          'landing': '/LandingPage.aspx',
          'studentHome': '/StudentHome.aspx',
          'profile': '/frmStudentProfile.aspx',
          'attendance':
              '/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==',
          'attendanceWinter':
              '/frmStudentCourseWiseAttendanceSummary.aspx?type=oWDaGIEioz7J86XGgqG4pg==',
          'attendanceWinningCamp':
              '/frmStudentWinningCampAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==',
          'timetable': '/frmMyTimeTable.aspx',
          'marks': '/frmStudentMarksView.aspx',
          'marksReappear': '/frmStudentReappearMarksView.aspx',
          'results': '/result.aspx',
          'dateSheet': '/frmStudentDatesheet.aspx',
          'courses': '/frmMyCourse.aspx',
          'feeDetails': '/frmAccountStudentDetails.aspx',
          'feeReceipts': '/frmAccountsStudentReceiptList.aspx',
          'hostel': '/frmStudenHostelDetails.aspx',
          'messBarcode': '/frmStudentHostelMessEntry.aspx',
          'hostelLeave': '/frmStudentHostelLeave.aspx',
          'dutyLeave': '/frmStudentApplyDutyLeave.aspx',
          'moocCoordinators': '/frmDLLMOOCCoordinatorList.aspx',
          'swcRequest': '/frmSWCRequest.aspx',
        },
        selectors: {
          'captchaImage': '#imgCaptcha',
          'loginUserId': 'txtUserId',
          'loginNextButton': 'btnNext',
          'loginPassword': 'txtLoginPassword',
          'loginCaptchaInput': 'txtcaptcha',
          'loginSubmitButton': 'btnLogin',
          'landingNavigateButton': 'bntNavigate',
          'attendanceGrid': '#SortTable',
          'attendanceSessionDropdown': '#ddlSession',
          'attendanceHiddenSession': '#hfdbSelSes',
          'timetableGrid': '#grdMain',
          'courseDetailGrid': '#ContentPlaceHolder1_grdCourseDetail',
          'marksSessionDropdown':
              '#ContentPlaceHolder1_wucStudentMarksView_ddlCAndPSession',
          'marksAccordion': '#accordion',
          'marksUpdatePanel': '#ContentPlaceHolder1_wucStudentMarksView_UP1',
          'coursesGrid': '#ContentPlaceHolder1_gvMyCourses',
          'moocGrid': '#ContentPlaceHolder1_grdMoocs',
          'receiptGrid':
              '#ContentPlaceHolder1_wucStudentAccountReceipt_gvAccountStudentReceiptList',
          'profileImage': '#ContentPlaceHolder1_imgStu',
          'studentNameLabel': '#ContentPlaceHolder1_lblName',
          'studentProgramLabel': '#ContentPlaceHolder1_lblProgramCode',
          'studentSectionLabel': '#ContentPlaceHolder1_lblCurrentSection',
          'studentSemesterLabel': '#ContentPlaceHolder1_lblCurrentSemester',
          'studentAdmissionYearLabel': '#ContentPlaceHolder1_lblAdmissionYear',
          'studentDobLabel': '#ContentPlaceHolder1_lblDob',
          'studentBloodGroupLabel': '#ContentPlaceHolder1_lblBloodGroup',
          'studentAddressLabel': '#ContentPlaceHolder1_lblAddress',
          'studentFatherLabel': '#ContentPlaceHolder1_lblFathername',
          'studentMotherLabel': '#ContentPlaceHolder1_lblMothername',
          'mentorGrid': '#ContentPlaceHolder1_gvStudentMentor',
          'contactsGrid': '#ContentPlaceHolder1_gvStudentContacts',
          'resultSessionDropdown': '#ContentPlaceHolder1_wucResult1_ddlSession',
          'resultCategoryDropdown':
              '#ContentPlaceHolder1_wucResult1_ddlCategory',
          'resultTypeDropdown': '#ContentPlaceHolder1_wucResult1_ddlResultType',
          'resultCgpaLabel': '#ContentPlaceHolder1_wucResult1_lblCGPA',
          'resultContainer': '#ContentPlaceHolder1_wucResult1_dlResult',
          'dateSheetTypeDropdown':
              '#ContentPlaceHolder1_wucStudentDateSheet_ddlDateSheetType',
          'dateSheetPanel': '#ContentPlaceHolder1_wucStudentDateSheet_upPnale',
          'activeNoticeTitle':
              '#ctl00_ContentPlaceHolder1_lvActiveNotice_ctrl0_lbltitleActive',
        },
        academicCalendar: AcademicCalendarConfig(
          semesterName: 'Even Semester 2026-27',
          semesterStart: '2027-01-11',
          semesterEnd: '2027-05-15',
          holidays: [
            PortalHoliday(date: '2027-01-26', name: 'Republic Day'),
            PortalHoliday(date: '2027-03-06', name: 'Maha Shivratri'),
            PortalHoliday(date: '2027-03-22', name: 'Holi'),
            PortalHoliday(date: '2027-04-14', name: 'Baisakhi / Ambedkar Jayanti'),
            PortalHoliday(date: '2027-04-15', name: 'Ram Navami'),
          ],
          examWindows: [
            ExamWindow(name: 'MST 1', start: '2027-02-22', end: '2027-02-27'),
            ExamWindow(name: 'MST 2', start: '2027-04-05', end: '2027-04-10'),
            ExamWindow(
              name: 'End Semester Finals',
              start: '2027-05-10',
              end: '2027-05-28',
            ),
          ],
        ),
        messMenuLabel: 'Default CU Hostel Menu',
        messMenu: [
          DayMessMenu(
            dayOfWeek: 'Mon',
            breakfast: 'Aloo Paratha, Curd, Pickle, Tea / Milk',
            lunch: 'Rajma Masala, Jeera Rice, Roti, Mix Veg, Salad',
            snacks: 'Samosa, Mint Chutney, Tea',
            dinner: 'Dal Makhani, Kadhai Paneer, Roti, Pulao, Kheer',
          ),
          DayMessMenu(
            dayOfWeek: 'Tue',
            breakfast: 'Poha, Jalebi, Boiled Eggs / Banana, Tea / Coffee',
            lunch: 'Chole, Bhature / Steamed Rice, Boondi Raita, Salad',
            snacks: 'Veg Sandwich, Tomato Ketchup, Tea',
            dinner: 'Yellow Dal Tadka, Aloo Gobhi, Roti, Rice, Custard',
          ),
          DayMessMenu(
            dayOfWeek: 'Wed',
            breakfast: 'Masala Dosa, Sambar, Coconut Chutney, Coffee',
            lunch: 'Kadhi Pakora, Steamed Rice, Dry Aloo Jeera, Roti',
            snacks: 'Bread Pakora, Chai',
            dinner:
                'Shahi Paneer / Egg Curry, Dal Fry, Roti, Jeera Rice, Gulab Jamun',
          ),
          DayMessMenu(
            dayOfWeek: 'Thu',
            breakfast: 'Paneer Paratha, Butter, Curd, Tea / Milk',
            lunch: 'Black Chana Curry, Rice, Bhindi Masala, Roti, Salad',
            snacks: 'Macaroni, Tea',
            dinner: 'Mix Dal, Matar Mushroom, Roti, Veg Biryani, Raita',
          ),
          DayMessMenu(
            dayOfWeek: 'Fri',
            breakfast: 'Idli, Vada, Sambar, Chutney, Tea / Coffee',
            lunch: 'Dal Tadka, Veg Pulao, Aloo Matar, Roti, Curd',
            snacks: 'Pav Bhaji, Tea',
            dinner: 'Paneer Butter Masala, Dal Fry, Butter Roti, Rice, Ice Cream',
          ),
          DayMessMenu(
            dayOfWeek: 'Sat',
            breakfast: 'Poori Bhaji, Halwa, Tea / Milk',
            lunch: 'Kala Chana, Steamed Rice, Lauki Chana, Roti, Raita',
            snacks: 'Maggi / Veg Puff, Chai',
            dinner: 'Dal Makhani, Soyabean Curry, Roti, Pulao, Sevaiyan',
          ),
          DayMessMenu(
            dayOfWeek: 'Sun',
            breakfast: 'Chole Kulche, Lassi / Tea, Seasonal Fruit',
            lunch: 'Special Thali — Dal, Paneer, Rice, Raita, Papad, Roti',
            snacks: 'Biscuits, Cold Coffee / Tea',
            dinner: 'Hyderabadi Veg/Egg Biryani, Mirchi Salan, Raita, Brownie',
          ),
        ],
      );
}
