import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:image/image.dart' as img;
import 'package:portal_engine/portal_engine.dart';
import 'package:portal_engine/src/ocr/cuims_captcha_templates.dart';
import 'package:test/test.dart';
import 'support/fake_portal_adapter.dart';

void main() {
  group('WebFormsHelper', () {
    const sampleLoginHtml = '''
      <html><body>
        <form action="/Login.aspx" method="post">
          <input type="hidden" name="__VIEWSTATE" value="abc123VS" />
          <input type="hidden" name="__VIEWSTATEGENERATOR" value="GEN99" />
          <input type="hidden" name="__EVENTVALIDATION" value="EV77" />
          <input type="text" name="txtUserId" />
          <img id="imgCaptcha" src="/Captcha.ashx" />
          <input type="submit" name="btnNext" value="NEXT" />
        </form>
      </body></html>
    ''';

    test('extracts hidden ASP.NET fields and detects login page', () {
      final doc = WebFormsHelper.parseHtml(sampleLoginHtml);
      expect(WebFormsHelper.hasViewState(doc), isTrue);
      final hidden = WebFormsHelper.extractHiddenFields(doc);
      expect(hidden['__VIEWSTATE'], 'abc123VS');
      expect(hidden['__VIEWSTATEGENERATOR'], 'GEN99');
      expect(hidden['__EVENTVALIDATION'], 'EV77');
      expect(WebFormsHelper.isLoginPage(sampleLoginHtml), isTrue);
    });

    test('builds postback payload with overrides', () {
      final doc = WebFormsHelper.parseHtml(sampleLoginHtml);
      final pb = WebFormsHelper.buildPostback(
        doc,
        eventTarget: 'ctl00\$ContentPlaceHolder1\$wucResult1\$ddlSession',
        overrides: {'ctl00\$ContentPlaceHolder1\$wucResult1\$ddlSession': '2026'},
      );
      expect(pb['__EVENTTARGET'], contains('ddlSession'));
      expect(pb['__VIEWSTATE'], 'abc123VS');
      expect(pb['ctl00\$ContentPlaceHolder1\$wucResult1\$ddlSession'], '2026');
    });
  });

  group('CuimsParsers', () {
    final parsers = CuimsParsers(PortalBundle.cuimsDefault());

    test('parses CUIMS attendance table', () {
      const html = '''
        <table id="SortTable">
          <tr><th>Code</th><th>Subject</th><th>Type</th><th>Faculty</th><th>Del</th><th>Att</th><th>DL</th><th>ML</th><th>%</th></tr>
          <tr><td>23CSH-312</td><td>Operating Systems</td><td>Lecture</td><td>Dr. Verma</td><td>30</td><td>21</td><td>2</td><td>1</td><td>80%</td></tr>
          <tr><td>23CSH-316</td><td>Computer Networks</td><td>Practical</td><td>Dr. Singh</td><td>20</td><td>14</td><td>0</td><td>0</td><td>70%</td></tr>
        </table>
      ''';
      final list = parsers.parseAttendance(html);
      expect(list, hasLength(2));
      expect(list[0].subjectCode, '23CSH-312');
      expect(list[0].effectiveAttended, 24);
      expect(list[0].percentage, closeTo(80.0, 0.01));
      expect(list[1].type, 'P');
      expect(list[1].percentage, closeTo(70.0, 0.01));
    });

    test('parses student profile and mentor contact', () {
      const html = '''
        <span id="ContentPlaceHolder1_lblName">Priya Verma</span>
        <span id="ContentPlaceHolder1_lblCurrentSection">23BCS-702</span>
        <span id="ctl00_ContentPlaceHolder1_lblFacultyAdvname">Dr. Harpreet Kaur</span>
        <div id="ContentPlaceHolder1_divStudentMentorDetails">
          Contact: harpreet.cse@cumail.in | 9815022341
        </div>
        <img id="ContentPlaceHolder1_imgStu" src="/showimage.aspx?id=1" />
      ''';
      final p = parsers.parseProfile(html, fallbackUid: '23BCS11111');
      expect(p.uid, '23BCS11111');
      expect(p.name, 'Priya Verma');
      expect(p.section, '23BCS-702');
      expect(p.mentorEmail, 'harpreet.cse@cumail.in');
      expect(p.mentorPhone, '9815022341');
      expect(p.photoUrl, 'https://students.cuchd.in/showimage.aspx?id=1');
    });

    test('parses weekly timetable matrix', () {
      const html = '''
        <table>
          <tr><th>Timing</th><th>Mon</th><th>Tue</th></tr>
          <tr><td>09:30 - 10:20</td><td>Operating Systems (L) 23CSH-312 Room B1-304</td><td>-</td></tr>
          <tr><td>10:20 - 11:10</td><td>Free</td><td>DBMS Lab (P) 23CSP-314 Room C3-Lab2</td></tr>
        </table>
      ''';
      final slots = parsers.parseTimetable(html);
      expect(slots, hasLength(2));
      expect(slots[0].dayOfWeek, 'Mon');
      expect(slots[0].subjectCode, '23CSH-312');
      expect(slots[0].room, 'B1-304');
      expect(slots[1].dayOfWeek, 'Tue');
      expect(slots[1].sessionType, 'P');
    });
  });

  group('AttendancePredictor', () {
    const timetable = [
      TimetableSlot(dayOfWeek: 'Mon', startTime: '09:30', endTime: '10:20', subjectCode: 'OS', subjectName: 'OS'),
      TimetableSlot(dayOfWeek: 'Tue', startTime: '09:30', endTime: '10:20', subjectCode: 'OS', subjectName: 'OS'),
      TimetableSlot(dayOfWeek: 'Wed', startTime: '09:30', endTime: '10:20', subjectCode: 'OS', subjectName: 'OS'),
    ];

    test('computes safe-to-skip and must-attend accurately', () {
      expect(AttendancePredictor.safeToSkip(effectiveAttended: 32, delivered: 40, targetPercent: 75), 2);
      expect(AttendancePredictor.mustAttend(effectiveAttended: 20, delivered: 30, targetPercent: 75), 10);
      expect(AttendancePredictor.safeToSkip(effectiveAttended: 20, delivered: 30, targetPercent: 75), 0);
    });

    test('skips holidays when counting scheduled classes and tomorrow advice', () {
      // 2027-01-25 is Monday, 2027-01-26 is Tuesday (Republic Day holiday)
      final count = AttendancePredictor.countScheduledClasses(
        subjectCode: 'OS',
        timetable: timetable,
        fromDate: DateTime(2027, 1, 24),
        days: 3, // Mon, Tue (holiday), Wed
        holidayDates: {'2027-01-26'},
      );
      expect(count, 2);

      final advice = AttendancePredictor.evaluateDate(
        targetDate: DateTime(2027, 1, 26),
        subjects: const [SubjectAttendance(subjectCode: 'OS', subjectName: 'OS', delivered: 20, attended: 10)],
        timetable: timetable,
        targetPercent: 75,
        holidayDates: {'2027-01-26'},
      );
      expect(advice.safeToSkipAll, isTrue);
      expect(advice.perSubject, isEmpty);
    });
  });

  group('GpaCalculator', () {
    test('calculates SGPA and projected CGPA', () {
      final sgpa = GpaCalculator.calculateSgpa(const [
        SubjectGrade(subjectCode: 'A', subjectName: 'A', credits: 4, grade: 'O'),
        SubjectGrade(subjectCode: 'B', subjectName: 'B', credits: 4, grade: 'A'),
      ]);
      expect(sgpa, closeTo(9.0, 0.001));

      final cgpa = GpaCalculator.calculateProjectedCgpa(
        completedSemesters: const [
          SemesterResult(
            semester: '1',
            session: '2025',
            sgpa: 8.0,
            cgpa: 8.0,
            subjects: [
              SubjectGrade(subjectCode: 'X', subjectName: 'X', credits: 8, grade: 'A'),
            ],
          ),
        ],
        simulatedSubjects: const [
          SubjectGrade(subjectCode: 'Y', subjectName: 'Y', credits: 8, grade: 'O'),
        ],
      );
      expect(cgpa, closeTo(9.0, 0.001));
    });
  });

  group('IcsExporter & RemoteBundleLoader & Queue', () {
    test('exports valid RFC 5545 calendar strings', () {
      final ics = IcsExporter.exportTimetable(const [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '09:30',
          endTime: '10:20',
          subjectCode: '23CSH-312',
          subjectName: 'Operating Systems',
          room: 'B1-304',
        ),
      ]);
      expect(ics, contains('BEGIN:VCALENDAR'));
      expect(ics, contains('RRULE:FREQ=WEEKLY;BYDAY=MO'));
      expect(ics, contains('SUMMARY:Operating Systems (Lecture)'));
      expect(ics, contains('LOCATION:B1-304'));
    });

    test('parses real 12h and 24h exam timeSlot values and falls back safely', () {
      final ics = IcsExporter.exportDateSheet(const [
        ExamScheduleEntry(
          subjectCode: 'CS1',
          subjectName: 'Algorithms',
          date: '2027-02-22',
          timeSlot: '01:30 PM - 04:30 PM',
        ),
        ExamScheduleEntry(
          subjectCode: 'CS2',
          subjectName: 'Networks',
          date: '2027-02-23',
          timeSlot: '10:00 - 12:00',
        ),
        ExamScheduleEntry(
          subjectCode: 'CS3',
          subjectName: 'DBMS',
          date: '2027-02-24',
          timeSlot: 'TBA',
        ),
      ]);
      expect(ics, contains('DTSTART:20270222T133000'));
      expect(ics, contains('DTEND:20270222T163000'));
      expect(ics, contains('DTSTART:20270223T100000'));
      expect(ics, contains('DTEND:20270223T120000'));
      expect(ics, contains('DTSTART:20270224T093000'));
      expect(ics, contains('DTEND:20270224T110000'));
    });

    test('verifies Ed25519 detached bundle signatures', () async {
      final algo = Ed25519();
      final keyPair = await algo.newKeyPair();
      final pub = await keyPair.extractPublicKey();
      const rawJson = '{"bundleVersion":2}';
      final sig = await algo.sign(utf8.encode(rawJson), keyPair: keyPair);

      final ok = await RemoteBundleLoader.verifySignature(
        rawJson: rawJson,
        signatureBase64: base64Encode(sig.bytes),
        publicKeyBase64: base64Encode(pub.bytes),
      );
      final tampered = await RemoteBundleLoader.verifySignature(
        rawJson: '{"bundleVersion":99}',
        signatureBase64: base64Encode(sig.bytes),
        publicKeyBase64: base64Encode(pub.bytes),
      );
      expect(ok, isTrue);
      expect(tampered, isFalse);
    });

    test('OperationQueue executes strictly FIFO', () async {
      final q = OperationQueue();
      final order = <int>[];
      await Future.wait([
        q.run(() async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          order.add(1);
        }),
        q.run(() async {
          order.add(2);
        }),
        q.run(() async {
          order.add(3);
        }),
      ]);
      expect(order, [1, 2, 3]);
    });

    test('LenientCookieJar handles CUIMS slash cookie names safely', () {
      final jar = LenientCookieJar();
      final uri = Uri.parse('https://students.cuchd.in/Login.aspx');
      jar.saveFromHeaders(uri, [
        'UIMSLoginCookie12/27/2026=abc=123==; path=/; HttpOnly',
        'ASP.NET_SessionId=xyz999; path=/',
      ]);
      final hdr = jar.cookieHeaderFor(uri);
      expect(hdr, contains('UIMSLoginCookie12/27/2026=abc=123=='));
      expect(hdr, contains('ASP.NET_SessionId=xyz999'));
      jar.clear();
      expect(jar.cookieHeaderFor(uri), isEmpty);
    });

    test('LenientCookieJar serializes and hydrates with host/path/expiry scoping', () {
      final jar = LenientCookieJar();
      jar.saveFromHeaders(
        Uri.parse('https://students.cuchd.in/app/Login.aspx'),
        [
          'ASP.NET_SessionId=sess1; Path=/; Max-Age=3600',
          'Scoped=valA; Path=/app; Max-Age=3600',
          'ShortLived=gone; Path=/; Max-Age=1',
        ],
      );
      final serialized = jar.toJsonString();

      final hydrated = LenientCookieJar();
      hydrated.loadFromJsonString(serialized);
      expect(
        hydrated.cookieHeaderFor(Uri.parse('https://students.cuchd.in/app/home')),
        contains('Scoped=valA'),
      );
      expect(
        hydrated.cookieHeaderFor(Uri.parse('https://students.cuchd.in/other')),
        isNot(contains('Scoped=valA')),
      );
      expect(
        hydrated.cookieHeaderFor(Uri.parse('https://other.cuchd.in/app/home')),
        isEmpty,
      );

      final laterJar = LenientCookieJar();
      laterJar.loadFromJsonString(
        serialized,
        nowUtc: DateTime.now().toUtc().add(const Duration(seconds: 5)),
      );
      expect(
        laterJar.cookieHeaderFor(Uri.parse('https://students.cuchd.in/app/home')),
        isNot(contains('ShortLived=gone')),
      );
    });

    test('PortalTransport blocks insecure http:// and non-allowlisted hosts', () async {
      final transport = PortalTransport(
        bundle: PortalBundle.cuimsDefault(),
        allowedHosts: CuimsMohaliAdapter.pinnedHosts,
      );
      final httpRes = await transport.get('http://students.cuchd.in/Login.aspx');
      expect(httpRes.isErr, isTrue);
      expect(httpRes.failureOrNull!.code, PortalErrorCode.insecureConnection);

      final evilRes = await transport.get('https://evil.example.com/Login.aspx');
      expect(evilRes.isErr, isTrue);
      expect(evilRes.failureOrNull!.code, PortalErrorCode.insecureConnection);

      final evilPost = await transport.postForm(
        'https://phish.cuchd.in.evil.com/Login.aspx',
        {'txtUserId': 'test'},
      );
      expect(evilPost.isErr, isTrue);
      expect(evilPost.failureOrNull!.code, PortalErrorCode.insecureConnection);

      expect(
        await transport.getBytes('https://other.example.com/a.png').then((r) => r.isErr),
        isTrue,
      );
      expect(Uint8List(0), isEmpty);
    });

    test('RemoteBundleLoader.fetch reports failure truthfully on invalid URL', () async {
      final res = await RemoteBundleLoader().fetch(
        bundleUrl: 'http://example.com/bundle.json',
        fallback: PortalBundle.cuimsDefault(),
        allowedBaseUrlHosts: CuimsMohaliAdapter.pinnedHosts,
      );
      expect(res.didUpdate, isFalse);
      expect(res.usedFallback, isTrue);
      expect(res.error, isNotNull);
    });
  });

  group('FakePortalAdapter', () {
    test('returns rich full snapshot with at-risk and safe subjects', () async {
      final adapter = FakePortalAdapter();
      final res = await adapter.fetchFullSnapshot();
      expect(res.isOk, isTrue);
      final snap = res.dataOrNull!;
      expect(snap.attendance.any((a) => a.percentage < 75), isTrue);
      expect(snap.attendance.any((a) => a.percentage >= 85), isTrue);
      expect(snap.timetable, isNotEmpty);
      expect(snap.results, hasLength(5));
      expect(snap.feeSummary?.receipts, isNotEmpty);
      expect(snap.notices, isNotEmpty);
    });
  });

  group('Bundle Sync Guard', () {
    test('config/cuims_bundle.json matches apps/mobile/assets/cuims_bundle.json', () {
      final rootConfig = File('../../config/cuims_bundle.json');
      final appAsset = File('../../apps/mobile/assets/cuims_bundle.json');
      if (!rootConfig.existsSync() || !appAsset.existsSync()) return;
      final a = rootConfig.readAsBytesSync();
      final b = appAsset.readAsBytesSync();
      expect(a, equals(b));
      final parsed = PortalBundle.fromJsonString(utf8.decode(a));
      expect(parsed.bundleVersion, PortalBundle.cuimsDefault().bundleVersion);
      expect(parsed.endpoints, equals(PortalBundle.cuimsDefault().endpoints));
    });
  });

  group('Sprint 2 Scrubbed Golden Fixtures', () {
    final parsers = CuimsParsers(PortalBundle.cuimsDefault());

    String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

    test('profile.html extracts personal, Student contact, mentor, and base64 photo', () {
      final p = parsers.parseProfile(fixture('profile.html'), fallbackUid: 'DEMO01');
      expect(p.uid, 'DEMO01');
      expect(p.name, 'Aarav Sample');
      expect(p.program, 'BE-CSE-DEMO');
      expect(p.semester, '3');
      expect(p.section, 'DEMO-SEC-A');
      expect(p.batch, '2025');
      expect(p.bloodGroup, 'O+');
      expect(p.dateOfBirth, '01 Jan 2005');
      expect(p.phone, '9000000002');
      expect(p.email, 'student@example.invalid');
      expect(p.mentorName, 'Dr. Mentor Example');
      expect(p.mentorCabin, contains('CSE'));
      expect(p.mentorCabin, contains('Assistant Professor'));
      expect(p.photoBase64, startsWith('/9j/4AAQ'));
    });

    test('timetable.html maps course titles, parses cell grammar and 12h PM afternoon slots', () {
      final slots = parsers.parseTimetable(fixture('timetable.html'));
      expect(slots, hasLength(4));

      final tueMorning = slots.firstWhere((s) => s.dayOfWeek == 'Tue');
      expect(tueMorning.startTime, '09:30');
      expect(tueMorning.endTime, '10:20');
      expect(tueMorning.subjectCode, '23CSH-312');
      expect(tueMorning.subjectName, 'Operating Systems');
      expect(tueMorning.sessionType, 'L');
      expect(tueMorning.group, 'All');
      expect(tueMorning.room, 'B1-304');

      final monNoon = slots.firstWhere((s) => s.dayOfWeek == 'Mon' && s.startTime == '11:10');
      expect(monNoon.endTime, '12:00');
      expect(monNoon.subjectName, 'Database Management Systems');

      final monAfternoon = slots.firstWhere((s) => s.dayOfWeek == 'Mon' && s.subjectCode == '23CSP-312');
      expect(monAfternoon.startTime, '13:40');
      expect(monAfternoon.endTime, '14:30');
      expect(monAfternoon.sessionType, 'P');
      expect(monAfternoon.group, 'B');
      expect(monAfternoon.room, 'C3-LAB2');
    });

    test('marks_delta.txt parses UpdatePanel delta and #accordion tables', () {
      final delta = fixture('marks_delta.txt');
      final hidden = WebFormsHelper.extractDeltaHiddenFields(delta);
      expect(hidden['__VIEWSTATE'], 'DUMMY_VS_123');
      final marks = parsers.parseMarksFromDelta(delta);
      expect(marks, hasLength(2));
      expect(marks[0].subjectCode, '23CSH-312');
      expect(marks[0].components, hasLength(2));
      expect(marks[0].components[0].obtained, 16.5);
      expect(marks[0].components[0].maxMarks, 20);
      expect(marks[1].subjectCode, '23CSH-314');
      expect(marks[1].components.single.obtained, 18);
    });

    test('results.html parses all semesters ascending with real per-semester SGPA and Qualified grades', () {
      final results = parsers.parseResults(fixture('results.html'));
      expect(results, hasLength(2));
      expect(results[0].semester, 'Sem 1');
      expect(results[0].sgpa, closeTo(7.90, 0.001));
      expect(results[0].cgpa, closeTo(8.15, 0.001));
      expect(results[1].semester, 'Sem 2');
      expect(results[1].sgpa, closeTo(8.40, 0.001));
      expect(results[1].subjects.any((s) => s.grade == 'Qualified'), isTrue);
    });

    test('attendance_getreport.json parses WebMethod JSON, reconciles overlapping DL/ML & handles pre-semester 0/0', () {
      final list = parsers.parseAttendanceJson(fixture('attendance_getreport.json'));
      expect(list, hasLength(3));
      // Overlapping DutyLeave=2 + DutyLeave_ADL=1 must reconcile to EligibilityAttended=23 (not 24).
      expect(list[0].subjectCode, '23CSH-312');
      expect(list[0].delivered, 28);
      expect(list[0].attended, 20);
      expect(list[0].dutyLeave, 2);
      expect(list[0].medicalLeave, 1);
      expect(list[0].effectiveAttended, 23);
      expect(list[0].percentage, closeTo(82.14, 0.02));
      expect(list[0].encryptCode, 'ENC_OS_01');
      // Active practical row
      expect(list[1].type, 'P');
      expect(list[1].delivered, 12);
      expect(list[1].attended, 10);
      expect(list[1].encryptCode, 'ENC_OSL_01');
      // Pre-semester 0/0 row (matches Dec 28 live CUIMS payload)
      expect(list[2].subjectCode, '23CST-314');
      expect(list[2].delivered, 0);
      expect(list[2].attended, 0);
      expect(list[2].encryptCode, 'ENC_PRE_01');
    });

    test('attendance_getfullreport.json unwraps C# Task<string> Result envelope', () {
      final lectures = parsers.parseFullAttendanceReportJson(
        fixture('attendance_getfullreport.json'),
        subjectCode: '23CSH-312',
      );
      expect(lectures, hasLength(2));
      expect(lectures[0].status, LectureStatus.present);
      expect(lectures[0].type, 'L');
      expect(lectures[1].status, LectureStatus.absent);
      expect(lectures[1].type, 'P');
    });

    test('announcements_webmethod.json strips delimiter and ignores survey widgets', () {
      final notices = parsers.parseAnnouncementsWebMethod(
        fixture('announcements_webmethod.json'),
      );
      expect(notices, hasLength(2));
      expect(notices.any((n) => n.title.contains('Exam Schedule')), isTrue);
      expect(notices.any((n) => n.title.contains('Library Hours')), isTrue);
      expect(notices.any((n) => n.body.contains('Skip')), isFalse);
    });

    test('datesheet_cbt_scrub.html strips Online-CBT auto-login tokens strictly', () {
      final exams = parsers.parseDateSheet(fixture('datesheet_cbt_scrub.html'));
      expect(exams, hasLength(2));
      expect(exams[0].subjectCode, '23CSH-312');
      expect(exams[0].room, 'Online-CBT (Block C1)');
      expect(exams[0].room, isNot(contains('amcatglobal')));
      expect(exams[0].room, isNot(contains('data=')));
      expect(exams[0].room, isNot(contains('eyJ1c2Vy')));
      expect(exams[1].room, 'Block B1-304');
    });

    test('error.html is rejected by WebFormsHelper.isErrorPage', () {
      expect(WebFormsHelper.isErrorPage(fixture('error.html')), isTrue);
      expect(
        WebFormsHelper.isErrorPage(
          '<html><body>ok</body></html>',
          finalUri: Uri.parse('https://students.cuchd.in/error.html'),
        ),
        isTrue,
      );
      expect(WebFormsHelper.isErrorPage('<html><body>Student Home</body></html>'), isFalse);
    });

    test('parses real 5-col courses, 4-col receipts, hostel, hostel leaves, and 7-col MOOCs', () {
      final courses = parsers.parseCourses('''
        <table id="ContentPlaceHolder1_gvMyCourses">
          <tr><th>Course Code</th><th>Course Name</th><th>Section</th><th>Type</th><th>Lecture Plan</th></tr>
          <tr><td>23CSH-312</td><td>Operating Systems</td><td>DEMO-A</td><td>Theory</td><td>Download</td></tr>
        </table>
      ''');
      expect(courses, hasLength(1));
      expect(courses.first.section, 'DEMO-A');
      expect(courses.first.category, 'Theory');

      final fees = parsers.parseFeeStatements(
        '<table><tr><td>Total Demand</td><td>100000</td></tr><tr><td>Total Paid</td><td>100000</td></tr></table>',
        '''
          <table id="ContentPlaceHolder1_wucStudentAccountReceipt_gvAccountStudentReceiptList">
            <tr><th>Financial Year</th><th>Receipt No</th><th>Receipt Date</th><th>Download</th></tr>
            <tr><td>2026-2027</td><td>UIE-1001</td><td>12 Jul 2026</td><td>Download</td></tr>
          </table>
        ''',
      );
      expect(fees.receipts, hasLength(1));
      expect(fees.receipts.first.receiptNo, 'UIE-1001');
      expect(fees.receipts.first.semester, '2026-2027');

      final hostel = parsers.parseHostel('''
        <table>
          <tr><td>Hostel Status</td><td>Allocated</td></tr>
          <tr><td>Hostel Name</td><td>Demo Hostel</td></tr>
          <tr><td>Room No</td><td>A-101</td></tr>
          <tr><td>Seater</td><td>3-Seater</td></tr>
        </table>
      ''');
      expect(hostel.isAllocated, isTrue);
      expect(hostel.roomNo, 'A-101');

      final hostelLeaves = parsers.parseHostelLeaves('''
        <table>
          <tr><th>Applied on</th><th>Name</th><th>Type</th><th>Purpose</th><th>Remarks</th><th>Action</th></tr>
          <tr><td>20 Dec 2026</td><td>Sample</td><td>Day Out</td><td>Home visit</td><td>Approved</td><td>-</td></tr>
        </table>
      ''');
      expect(hostelLeaves, hasLength(1));
      expect(hostelLeaves.first.type, 'Day Out');

      final moocs = parsers.parseMoocCoordinators('''
        <table>
          <tr><th>Institute Name</th><th>Program Name</th><th>Facutly Coordinator Name</th><th>Email id</th><th>Phone number</th><th>Room No (Seating)</th><th>Block (Seating)</th></tr>
          <tr><td>UIE</td><td>CSE</td><td>Dr. Coord</td><td>c@example.invalid</td><td>9000000099</td><td>204</td><td>B1</td></tr>
        </table>
      ''');
      expect(moocs, hasLength(1));
      expect(moocs.first.coordinatorName, 'Dr. Coord');
      expect(moocs.first.platform, 'Room 204, Block B1');
    });

    test('Sprint 8 scrubbed fixtures verify fees, receipts, courses, hostel, empty leaves & moocs', () {
      final courses = parsers.parseCourses(fixture('courses.html'));
      expect(courses, hasLength(3));
      expect(courses[0].category, 'Theory');
      expect(courses[0].coursePlanUrl, startsWith('cuims://lecture-plan?'));
      final lp0 = parseLecturePlanUri(courses[0].coursePlanUrl);
      expect(lp0.eventTarget, r'ctl00$ContentPlaceHolder1$gvMyCourses$ctl02$btnDownloadLP');
      expect(lp0.eventArg, isEmpty);
      expect(lp0.courseCode, '23CSH-312');
      expect(courses[1].category, 'Practical');
      expect(courses[1].coursePlanUrl, isEmpty);
      expect(courses[2].category, 'Theory/Practical');
      final lp2 = parseLecturePlanUri(courses[2].coursePlanUrl);
      expect(lp2.eventTarget, r'ctl00$ContentPlaceHolder1$gvMyCourses$ctl04$btnDownloadLP');
      expect(lp2.courseCode, '23CST-314');

      // Legacy bare URI fallback stays compatible
      final legacy = parseLecturePlanUri('cuims://lecture-plan', fallbackCode: '23CST-999');
      expect(legacy.eventTarget, isEmpty);
      expect(legacy.courseCode, '23CST-999');

      // isValidPdfBytes checks %PDF- magic header and > 100 bytes
      final validPdf = Uint8List.fromList([
        ...('%PDF-1.4\n'.codeUnits),
        ...List<int>.filled(120, 0x20),
      ]);
      final htmlBytes = Uint8List.fromList('<html><body>error</body></html>'.codeUnits);
      final tinyPdf = Uint8List.fromList('%PDF-1.4'.codeUnits);
      expect(isValidPdfBytes(validPdf), isTrue);
      expect(isValidPdfBytes(htmlBytes), isFalse);
      expect(isValidPdfBytes(tinyPdf), isFalse);
      expect(isValidPdfBytes(Uint8List(0)), isFalse);

      final fees = parsers.parseFeeStatements(
        fixture('fees.html'),
        fixture('fees_receipts.html'),
      );
      // Only the 2 SUCCESS payments (50000 + 45000.50) are summed; FAILED is excluded.
      expect(fees.totalPaid, closeTo(95000.50, 0.01));
      expect(fees.totalDemand, closeTo(95000.50, 0.01));
      expect(fees.balanceDue, closeTo(0.0, 0.01));
      expect(fees.dueDate, '2 paid • 1 failed online');
      // 2 official receipts + 2 successful online payments.
      expect(fees.receipts, hasLength(4));
      expect(fees.receipts[0].receiptNo, 'UIE-100001');
      expect(fees.receipts[2].receiptNo, 'TXN-DEMO-001');
      expect(fees.receipts[2].amount, closeTo(50000, 0.01));
      expect(fees.receipts[3].receiptNo, 'TXN-DEMO-002');
      expect(fees.receipts[3].amount, closeTo(45000.50, 0.01));

      final hostel = parsers.parseHostel(fixture('hostel.html'));
      expect(hostel.isAllocated, isTrue);
      expect(hostel.hostelName, 'Demo Hall');
      expect(hostel.roomNo, 'A-101');
      expect(hostel.seaterType, '4-Seater AC');
      expect(hostel.block, 'Reported On Time');

      // Phantom `["", "()", "", "", "", ""]` CUIMS placeholder row must be filtered out.
      final leaves = parsers.parseHostelLeaves(fixture('hostel_leave.html'));
      expect(leaves, isEmpty);

      // Repeated header row inside MOOCs table must be skipped cleanly.
      final moocs = parsers.parseMoocCoordinators(fixture('moocs.html'));
      expect(moocs, hasLength(2));
      expect(moocs[0].coordinatorName, 'Dr. Coord Alpha');
      expect(moocs[0].platform, 'Room 204, Block B1');
      expect(moocs[1].coordinatorName, 'Prof. Coord Beta');
    });

    test('detectImageExtension distinguishes JPEG and PNG magic bytes', () {
      expect(WebFormsHelper.detectImageExtension([0xFF, 0xD8, 0xFF, 0xE0]), 'jpg');
      expect(WebFormsHelper.detectImageExtension([0x89, 0x50, 0x4E, 0x47]), 'png');
    });

    test('FakePortalAdapter.fetchMessBarcode returns transient token', () async {
      final res = await FakePortalAdapter().fetchMessBarcode();
      expect(res.isOk, isTrue);
      final token = res.dataOrNull!;
      expect(token.code, isNotEmpty);
      expect(token.sessionExpired, isFalse);
      expect(token.validSeconds, 12);
    });

    test('messages_webmethod.json parses .divStudentMyMessages items and ignores footer tabs', () {
      final msgs = parsers.parseStudentMessagesWebMethod(
        fixture('messages_webmethod.json'),
      );
      expect(msgs, hasLength(1));
      expect(msgs.first.body, contains('submit pending sample documents'));
      expect(msgs.first.body, isNot(startsWith('1.')));
      expect(msgs.first.body, isNot(contains('Leave Message')));
      expect(msgs.first.body, isNot(contains('Other Message')));
      expect(msgs.first.date, '30 Dec 2026');
      expect(msgs.first.category, 'Important');
    });

    test('announcements_webmethod.json handles empty div_Announcements cleanly', () {
      const emptyResp = '{"d":"--IsNewAnnouncement--1--IsNewAnnouncement--<form><div id=\\"div_Announcements\\"><style>.stickto_top{color:red;}</style></div></form>"}';
      expect(parsers.parseAnnouncementsWebMethod(emptyResp), isEmpty);
    });

    test('LenientCookieJar ignores empty cookie deletes from error.html and masks trace URIs', () {
      final jar = LenientCookieJar();
      jar.saveFromHeaders(
        Uri.parse('https://students.cuchd.in/StudentHome.aspx'),
        ['ASP.NET_SessionId=KEEP_ME; Path=/'],
      );
      jar.saveFromHeaders(
        Uri.parse('https://students.cuchd.in/error.html'),
        ['ASP.NET_SessionId=; Path=/'],
        ignoreEmptyDeletes: true,
      );
      expect(
        jar.cookieHeaderFor(Uri.parse('https://students.cuchd.in/frmMyTimeTable.aspx')),
        contains('ASP.NET_SessionId=KEEP_ME'),
      );

      final scrubbed = PortalTransport.scrubUriForTrace(
        Uri.parse('https://students.cuchd.in/Login.aspx?identifier1=SECRET1&identifier2=SECRET2'),
      );
      expect(scrubbed, '/Login.aspx?identifier1=<MASKED>&identifier2=<MASKED>');
      expect(scrubbed, isNot(contains('SECRET')));

      final keptType = PortalTransport.scrubUriForTrace(
        Uri.parse('https://students.cuchd.in/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw=='),
      );
      expect(keptType, contains('type=etgkYfqBdH1fSfc255iYGw=='));

      final meta = LenientCookieJar.inspectSetCookieHeaders([
        'ASP.NET_SessionId=; Path=/',
        'UIMSLoginCookie12/27/2026=SUPER_SECRET_VALUE; Path=/',
      ]);
      expect(meta[0].name, 'ASP.NET_SessionId');
      expect(meta[0].empty, isTrue);
      expect(meta[1].name, 'UIMSLoginCookie12/27/2026');
      expect(meta[1].empty, isFalse);
      expect(meta.toString(), isNot(contains('SUPER_SECRET_VALUE')));
    });

    test('postJson does not leak Content-Type or X-Requested-With onto subsequent GET', () async {
      final captured = <String, Map<String, String>>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        final hdrs = <String, String>{};
        req.headers.forEach((k, v) => hdrs[k.toLowerCase()] = v.join(','));
        captured['${req.method} ${req.uri.path}'] = hdrs;
        req.response.statusCode = 200;
        req.response.write('{"d":"ok"}');
        await req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}';
      final bundle = PortalBundle(
        bundleVersion: 2,
        portalId: 'test',
        baseUrl: base,
        headers: const {'Accept': 'text/html'},
        pacing: const PacingConfig(minDelayMs: 0, jitterMs: 0),
        endpoints: const {},
        selectors: const {},
      );
      final transport = PortalTransport(
        bundle: bundle,
        allowInsecureLocalhostForTests: true,
      );
      await transport.postJson('/wm', const {'a': 1});
      final getRes = await transport.get('/page');

      expect(getRes.isOk, isTrue);
      expect(captured['POST /wm']?['x-requested-with'], 'XMLHttpRequest');
      expect(captured['GET /page']?['x-requested-with'], isNull);
      expect(captured['GET /page']?['content-type'], isNull);
      expect(getRes.dataOrNull?.trace?.sentHeaderNames, isNot(contains('X-Requested-With')));
    });

    test('LenientCookieJar rejects empty values, emits clean headers & integer-only lengths', () {
      final jar = LenientCookieJar();
      jar.saveFromHeaders(
        Uri.parse('https://students.cuchd.in/Login.aspx'),
        [
          'ASP.NET_SessionId=SESSION_VALUE_24_BYTES__; Path=/',
          'UIMSLoginCookie12/27/2026=DATE_COOKIE_VALUE; Path=/',
          'EmptyCookie=; Path=/',
        ],
      );
      final uri = Uri.parse('https://students.cuchd.in/StudentHome.aspx');
      final hdr = jar.cookieHeaderFor(uri);
      expect(hdr, isNot(contains('EmptyCookie')));
      expect(hdr.endsWith(';'), isFalse);
      final lengths = jar.cookieValueLengthsFor(uri);
      expect(lengths['ASP.NET_SessionId'], 24);
      expect(lengths['UIMSLoginCookie12/27/2026'], 17);
      expect(lengths.containsKey('EmptyCookie'), isFalse);

      // Corrupt persisted JSON with an empty cookie value must be ignored on hydrate.
      final jar2 = LenientCookieJar()
        ..loadFromJsonString(
          '{"v":1,"hosts":{"students.cuchd.in":[{"name":"ASP.NET_SessionId","value":"","path":"/"},{"name":"Valid","value":"abc","path":"/"}]}}',
        );
      expect(jar2.cookieHeaderFor(uri), 'Valid=abc');
      expect(jar2.cookieValueLengthsFor(uri), {'Valid': 3});

      // Empty Set-Cookie on /Login.aspx removes the abandoned cookie instead of storing "".
      jar.saveFromHeaders(
        Uri.parse('https://students.cuchd.in/Login.aspx'),
        ['ASP.NET_SessionId=; Path=/'],
      );
      expect(jar.cookieValueLengthsFor(uri).containsKey('ASP.NET_SessionId'), isFalse);
    });

    test('PortalTransport sends scoped Chrome Sec-Fetch headers and records cookieValueLengths', () async {
      final captured = <String, Map<String, String>>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        final hdrs = <String, String>{};
        req.headers.forEach((k, v) => hdrs[k.toLowerCase()] = v.join(','));
        captured['${req.method} ${req.uri.path}'] = hdrs;
        if (req.uri.path == '/post-redir') {
          req.response.statusCode = 302;
          req.response.headers.add('Set-Cookie', 'ASP.NET_SessionId=SESSION1234567890; Path=/');
          req.response.headers.add('Location', '/after-redir');
        } else {
          req.response.statusCode = 200;
          req.response.write('ok');
        }
        await req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}';
      final bundle = PortalBundle(
        bundleVersion: 4,
        portalId: 'test',
        baseUrl: base,
        headers: const {'Accept': 'text/html'},
        pacing: const PacingConfig(minDelayMs: 0, jitterMs: 0),
        endpoints: const {},
        selectors: const {},
      );
      final transport = PortalTransport(
        bundle: bundle,
        allowInsecureLocalhostForTests: true,
      );

      final redirRes = await transport.postForm(
        '/post-redir',
        const {'k': 'v'},
        headers: {'Origin': base, 'Referer': '$base/login'},
      );
      expect(redirRes.isOk, isTrue);
      // Redirect GET must NOT carry Origin or Content-Type from the POST.
      expect(captured['GET /after-redir']?['origin'], isNull);
      expect(captured['GET /after-redir']?['content-type'], isNull);
      expect(captured['GET /after-redir']?['sec-fetch-dest'], 'document');
      expect(captured['GET /after-redir']?['upgrade-insecure-requests'], '1');

      final getRes = await transport.get('/page', headers: {'Referer': '$base/after-redir'});
      expect(getRes.isOk, isTrue);
      expect(captured['GET /page']?['sec-fetch-site'], 'same-origin');
      expect(captured['GET /page']?['sec-fetch-mode'], 'navigate');
      expect(captured['GET /page']?['sec-fetch-dest'], 'document');
      expect(captured['GET /page']?['upgrade-insecure-requests'], '1');
      expect(getRes.dataOrNull?.trace?.cookieValueLengths, {'ASP.NET_SessionId': 17});
      expect(getRes.dataOrNull?.trace?.toJson().toString(), isNot(contains('SESSION1234567890')));

      final wmRes = await transport.postJson('/wm', const {'a': 1}, headers: {'Referer': '$base/page'});
      expect(wmRes.isOk, isTrue);
      expect(captured['POST /wm']?['sec-fetch-mode'], 'cors');
      expect(captured['POST /wm']?['sec-fetch-dest'], 'empty');
      expect(captured['POST /wm']?['upgrade-insecure-requests'], isNull);

      PortalHttpTrace? imgTrace;
      final imgRes = await transport.getBytes(
        '/img',
        headers: {'Referer': '$base/page'},
        onTrace: (t) => imgTrace = t,
      );
      expect(imgRes.isOk, isTrue);
      expect(captured['GET /img']?['sec-fetch-dest'], 'image');
      expect(captured['GET /img']?['sec-fetch-mode'], 'no-cors');
      expect(imgTrace?.cookieValueLengths, {'ASP.NET_SessionId': 17});
    });

    test('CuimsCaptchaOcr solves synthetic noisy-grid captchas & handles confusables/bad bytes safely', () {
      Uint8List renderSynthetic(String text, {int spacing = 12}) {
        final canvas = img.Image(width: 100, height: 30);
        // Light cream background with colored noise grid lines (luma 160..240)
        for (var y = 0; y < 30; y++) {
          for (var x = 0; x < 100; x++) {
            final isGrid = (x % 6 == 0) || (y % 6 == 0);
            canvas.setPixelRgb(
              x,
              y,
              isGrid ? 165 : 248,
              isGrid ? 185 : 250,
              isGrid ? 215 : 246,
            );
          }
        }
        var baseX = 3;
        for (final ch in text.split('')) {
          final idx = kCuimsCaptchaCharset.indexOf(ch);
          final rows = kCuimsGlyphRows[idx];
          for (var y = 0; y < kCuimsGlyphHeight; y++) {
            final mask = rows[y];
            for (var x = 0; x < kCuimsGlyphWidth; x++) {
              if (((mask >> x) & 1) == 1) {
                canvas.setPixelRgb(baseX + x, kCuimsRefTopY + y, 8, 8, 8);
              }
            }
          }
          baseX += spacing;
        }
        return Uint8List.fromList(img.encodeJpg(canvas, quality: 90));
      }

      final r1 = CuimsCaptchaOcr.solve(renderSynthetic('0O1l'));
      expect(r1.text, '0O1l');
      expect(r1.confidence, greaterThanOrEqualTo(0.85));

      final r2 = CuimsCaptchaOcr.solve(renderSynthetic('I9Za'));
      expect(r2.text, 'I9Za');
      expect(r2.confidence, greaterThanOrEqualTo(0.85));

      // Corrupt & empty inputs must not throw.
      expect(CuimsCaptchaOcr.solve(Uint8List(0)).isEmpty, isTrue);
      expect(CuimsCaptchaOcr.solve(Uint8List.fromList([1, 2, 3, 4])).isEmpty, isTrue);

      // Bundle remote kill-switch defaults to true and parses false accurately.
      expect(PortalBundle.cuimsDefault().ocrEnabled, isTrue);
      final killed = PortalBundle.fromJson({
        'bundleVersion': 5,
        'portalId': 'cuims_mohali',
        'baseUrl': 'https://students.cuchd.in',
        'ocrEnabled': false,
      });
      expect(killed.ocrEnabled, isFalse);
    });

    test('extracts getReport positional params, parses DisplaySubjectDetails & detects delta pageRedirect', () {
      final params = parsers.extractAttendanceReportParams(
        fixture('attendance_init.html'),
      );
      expect(params, isNotNull);
      expect(params!.encryptedUid, 'DUMMY_ENC_UID_TOKEN_01');
      expect(params.sessionCode, '26272');

      final subj = parsers.parseSubjectDetailsWebMethod(
        fixture('subject_details_webmethod.json'),
      );
      expect(subj.semester, '4');
      expect(subj.subjects, hasLength(2));
      expect(subj.subjects[0].subjectCode, '23CSH-312');
      expect(subj.subjects[0].attended, 83);
      expect(subj.subjects[1].attended, 74);

      const emptySubj =
          '{"d":"<div id=\\"ctl02_div_empty_subjects\\"><table><tr><th>Subject</th><th>Sem.</th><th>%</th></tr><tr><td colspan=\\"3\\">No Subject registered in your account</td></tr></table></div>"}';
      expect(parsers.parseSubjectDetailsWebMethod(emptySubj).subjects, isEmpty);

      expect(
        WebFormsHelper.extractDeltaRedirect('1|#||4|13|pageRedirect||%2ferror.html|'),
        '/error.html',
      );
      expect(
        WebFormsHelper.extractDeltaRedirect('1|#||4|13|pageRedirect||%2fLogin.aspx|'),
        '/Login.aspx',
      );
    });

    test('single-IP connectionFactory pins remoteIp & OCR threshold tuned to 0.72', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        req.response.statusCode = 200;
        req.response.write('ok');
        await req.response.close();
      });

      final bundle = PortalBundle(
        bundleVersion: 6,
        portalId: 'test',
        baseUrl: 'http://127.0.0.1:${server.port}',
        headers: const {'Accept': 'text/html'},
        pacing: const PacingConfig(minDelayMs: 0, jitterMs: 0),
        endpoints: const {},
        selectors: const {},
      );
      final transport = PortalTransport(
        bundle: bundle,
        allowInsecureLocalhostForTests: true,
      );
      final res = await transport.get('/hello', isPageNavigation: true);
      expect(res.isOk, isTrue);
      expect(transport.pinnedIpFor('127.0.0.1'), '127.0.0.1');
      expect(res.dataOrNull?.trace?.remoteIp, '127.0.0.1');
      await transport.clearCookies();
      expect(transport.pinnedIpFor('127.0.0.1'), isNull);

      expect(CuimsCaptchaOcr.defaultAutoSubmitThreshold, 0.72);
      expect(PortalBundle.cuimsDefault().bundleVersion, 8);
      expect(PortalBundle.cuimsDefault().pacing.pageMinDelayMs, 4200);
      expect(PortalBundle.cuimsDefault().pacing.pageJitterMs, 400);
      expect(PortalBundle.cuimsDefault().pacing.minDelayMs, 350);
    });

    test('AspxPageRateLimiter enforces >= 4.2s gap and max 2 pages per 9.5s rolling window', () async {
      var now = DateTime.utc(2026, 12, 28, 8, 0, 0);
      final timestamps = <DateTime>[];
      final limiter = AspxPageRateLimiter(
        minGapMs: 4200,
        jitterMs: 0,
        windowMs: 9500,
        maxPerWindow: 2,
        clock: () => now,
        sleeper: (d) async => now = now.add(d),
      );

      // Record Step 4 StudentHome.aspx landing
      limiter.recordPageLoad(now);
      timestamps.add(now);

      // Run 4 consecutive .aspx navigations
      for (var i = 0; i < 4; i++) {
        await limiter.pace();
        timestamps.add(now);
      }

      // Every adjacent pair must be >= 4,200 ms apart.
      for (var i = 1; i < timestamps.length; i++) {
        expect(
          timestamps[i].difference(timestamps[i - 1]).inMilliseconds,
          greaterThanOrEqualTo(4200),
        );
      }
      // Every 3-page span (i-2 -> i) must be >= 9,500 ms apart.
      for (var i = 2; i < timestamps.length; i++) {
        expect(
          timestamps[i].difference(timestamps[i - 2]).inMilliseconds,
          greaterThanOrEqualTo(9500),
        );
      }
    });

    test('fetchMarks dropdown postback + fetchDateSheet respect >= 4.2s / 9.5s rate window', () async {
      var now = DateTime.utc(2026, 12, 28, 8, 30, 0);
      final hitTimes = <DateTime>[];
      final fake = _FakeBrowserTransport(
        onPageOrPostback: () => hitTimes.add(now),
      );
      final limiter = AspxPageRateLimiter(
        minGapMs: 4200,
        jitterMs: 0,
        windowMs: 9500,
        maxPerWindow: 2,
        clock: () => now,
        sleeper: (d) async => now = now.add(d),
      );
      final adapter = CuimsMohaliAdapter(
        browserTransport: fake,
        pageRateLimiter: limiter,
      );

      final marksRes = await adapter.fetchMarks();
      expect(marksRes.isOk, isTrue);
      expect(marksRes.dataOrNull!.first.semester, 'Session 26271');
      final dsRes = await adapter.fetchDateSheet();
      expect(dsRes.isOk, isTrue);

      // Exactly 3 .aspx lifecycle hits: marks GET -> dropdown postback -> datesheet GET.
      expect(hitTimes, hasLength(3));
      expect(hitTimes[1].difference(hitTimes[0]).inMilliseconds, greaterThanOrEqualTo(4200));
      expect(hitTimes[2].difference(hitTimes[1]).inMilliseconds, greaterThanOrEqualTo(4200));
      expect(hitTimes[2].difference(hitTimes[0]).inMilliseconds, greaterThanOrEqualTo(9500));
    });

    test('parseMarks skips non-numeric - Grade summary rows and captures active session', () {
      final parsed = parsers.parseMarks('''
        <html><body>
          <select id="ContentPlaceHolder1_wucStudentMarksView_ddlCAndPSession">
            <option selected="selected" value="26271">PreviousSession-26271</option>
          </select>
          <div id="accordion">
            <h3>Operating Systems (23CSH-312)</h3>
            <div><table>
              <tr><th>Exam Description</th><th>Max. Marks</th><th>Marks Obtd.</th></tr>
              <tr><td>MST-1 Hybrid</td><td>20</td><td>16.5</td></tr>
              <tr><td>- Grade</td><td>-</td><td>B+</td></tr>
            </table></div>
          </div>
        </body></html>
      ''');
      expect(parsed, hasLength(1));
      expect(parsed.first.semester, 'Session 26271');
      expect(parsed.first.components, hasLength(1));
      expect(parsed.first.components.first.title, 'MST-1 Hybrid');
      expect(parsed.first.components.first.obtained, 16.5);
    });

    test('runAllTabsProbe triggers one-shot mid-run recovery when a tab hits error.html', () async {
      final fake = _FakeBrowserTransport(failDateSheetOnce: true);
      final zeroLimiter = AspxPageRateLimiter(
        minGapMs: 0,
        jitterMs: 0,
        windowMs: 0,
        maxPerWindow: 99,
      );
      final adapter = CuimsMohaliAdapter(
        browserTransport: fake,
        pageRateLimiter: zeroLimiter,
      );
      var recoveryCalls = 0;
      final res = await adapter.runAllTabsProbe(
        onSessionPoisoned: () async {
          recoveryCalls++;
          return true;
        },
      );
      expect(res.isOk, isTrue);
      expect(recoveryCalls, 1);
      expect(res.dataOrNull!.capturedCount, 12);
    });

    test('CuimsMohaliAdapter runAllTabsProbe walks all 12 steps and flags poisoned session', () async {
      final fake = _FakeBrowserTransport();
      final zeroLimiter = AspxPageRateLimiter(
        minGapMs: 0,
        jitterMs: 0,
        windowMs: 0,
        maxPerWindow: 99,
      );
      final adapter = CuimsMohaliAdapter(
        browserTransport: fake,
        pageRateLimiter: zeroLimiter,
      );
      final probeRes = await adapter.runAllTabsProbe();
      expect(probeRes.isOk, isTrue);
      final data = probeRes.dataOrNull!;
      expect(data.totalCount, 12);
      expect(data.capturedCount, 12);
      expect(fake.webMethodPaths.any((p) => p.contains('GetFullReport')), isTrue);
      expect(fake.selectedDropdownValues, contains('26271'));
      expect(adapter.lastSessionPoisoned, isTrue);
    });

    test('normalizeCourseCode matches hyphenated and suffixed course codes', () {
      expect(normalizeCourseCode('24CSH-201'), '24CSH201');
      expect(normalizeCourseCode('24CSH201 (T)'), '24CSH201');
      expect(normalizeCourseCode(' 24csh-201 (P) '), '24CSH201');
      expect(normalizeCourseCode('24CST-310-T'), '24CST310');
      expect(normalizeCourseCode('24CSP-105-P'), '24CSP105');

      final parsers = CuimsParsers(PortalBundle.cuimsDefault());
      final courses = parsers.parseCourses('''
        <html><body>
          <table id="ContentPlaceHolder1_gvMyCourses">
            <tr><th>Code</th><th>Course Name</th><th>Section</th><th>Type</th><th>Lecture Plan</th></tr>
            <tr>
              <td>24CSH201 (T)</td>
              <td>Algorithms</td>
              <td>24BCS-601-A</td>
              <td>Theory</td>
              <td><a id="ContentPlaceHolder1_gvMyCourses_btnDownloadLP_0" href="javascript:__doPostBack('ctl00\$ContentPlaceHolder1\$gvMyCourses\$ctl02\$btnDownloadLP','')">Download</a></td>
            </tr>
          </table>
        </body></html>
      ''');
      expect(courses, hasLength(1));
      final lp = parseLecturePlanUri(courses.first.coursePlanUrl);
      expect(
        lp.eventTarget,
        r'ctl00$ContentPlaceHolder1$gvMyCourses$ctl02$btnDownloadLP',
      );
      expect(normalizeCourseCode(lp.courseCode), '24CSH201');
    });

    test('parseDateSheet handles nbsp/newline dates, prefers New SlotNo & extracts Important Messages', () {
      final parsers = CuimsParsers(PortalBundle.cuimsDefault());
      final exams = parsers.parseDateSheet('''
        <html><body>
          <div id="ContentPlaceHolder1_wucStudentDateSheet_upPnale">
            <table>
              <tr>
                <th>Exam Type</th><th>datesheettype</th><th>Course code</th><th>Course Name</th>
                <th>SlotNo</th><th>UID</th><th>New SlotNo</th><th>Exam Date</th>
                <th>Exam Timing</th><th>Exam Venue</th><th>Mode OF Exam</th><th>Error Reporting</th>
              </tr>
              <tr>
                <td>Regular</td><td>Final</td><td>25CSX-101</td><td>DATA STRUCTURES</td>
                <td>30</td><td>DEMO</td><td>&nbsp;</td><td>10 Dec\u00A02026</td>
                <td>13:30</td><td>B4</td><td>Offline</td><td>-</td>
              </tr>
              <tr>
                <td>Regular</td><td>Final</td><td>25CSX-102</td><td>COMPUTER NETWORKS</td>
                <td>26</td><td>DEMO</td><td>29</td><td>08 Dec\n2026</td>
                <td>09:30</td><td>Online Exam Link (Block no.- C3)</td><td>Online-CBT</td><td>-</td>
              </tr>
              <tr>
                <td>Regular</td><td>Final</td><td>25CSX-103</td><td>DISCRETE MATH</td>
                <td>18</td><td>DEMO</td><td>-</td><td>28 Nov 2026</td>
                <td>13:30</td><td>B4</td><td>Offline</td><td>-</td>
              </tr>
            </table>
          </div>
        </body></html>
      ''');
      expect(exams, hasLength(3));
      expect(exams[0].category, 'Final');
      expect(exams[0].date, '10 Dec 2026');
      expect(exams[0].seatNo, '30');
      expect(exams[0].room, 'B4');
      expect(exams[1].category, 'Final');
      expect(exams[1].date, '08 Dec 2026');
      expect(exams[1].seatNo, '29'); // New SlotNo preferred over SlotNo 26
      expect(exams[1].room, 'Online-CBT (Block C3)');
      expect(exams[2].category, 'Final');
      expect(exams[2].date, '28 Nov 2026');
      expect(exams[2].seatNo, '18'); // '-' ignored cleanly

      final stageExams = parsers.parseDateSheet('''
        <html><body>
          <div id="ContentPlaceHolder1_wucStudentDateSheet_upPnale">
            <table>
              <tr>
                <th>Exam Type</th><th>datesheettype</th><th>Course code</th><th>Course Name</th>
                <th>SlotNo</th><th>UID</th><th>New SlotNo</th><th>Exam Date</th>
                <th>Exam Timing</th><th>Exam Venue</th><th>Mode OF Exam</th><th>Error Reporting</th>
              </tr>
              <tr>
                <td>Regular</td><td>mst 1</td><td>25CSX-201</td><td>ALGORITHMS</td>
                <td>12</td><td>DEMO</td><td>&nbsp;</td><td>12 Feb 2027</td>
                <td>09:30</td><td>B2</td><td>Offline</td><td>-</td>
              </tr>
              <tr>
                <td>Reappear</td><td>MST-2</td><td>25CSX-202</td><td>OPERATING SYSTEMS</td>
                <td>14</td><td>DEMO</td><td>&nbsp;</td><td>14 Mar 2027</td>
                <td>13:30</td><td>C1</td><td>Offline</td><td>-</td>
              </tr>
              <tr>
                <td>Improvement</td><td>Final</td><td>25CSX-203</td><td>DATABASES</td>
                <td>19</td><td>DEMO</td><td>&nbsp;</td><td>20 May 2027</td>
                <td>09:30</td><td>B4</td><td>Offline</td><td>-</td>
              </tr>
            </table>
          </div>
        </body></html>
      ''');
      expect(stageExams[0].category, 'MST-1');
      expect(stageExams[1].category, 'MST-2 · Reappear');
      expect(stageExams[2].category, 'Final · Improvement');

      final impMsgs = parsers.parseImportantMessagesHtml('''
        <html><body>
          <div class="divStudentMyMessages">
            <div class="scroll-bar imp-msg-list">
              <ul>
                <li>1. Pending Documents: Please submit migration certificate at Block-B1 (Room No.208).</li>
                <li>2. Exam Seating Notice: 25CSX-101 Data Structures will be held in Room No. 305, Block B4.</li>
              </ul>
            </div>
          </div>
        </body></html>
      ''');
      expect(impMsgs, hasLength(2));
      expect(impMsgs[0], contains('Pending Documents'));
      expect(impMsgs[1], contains('25CSX-101'));
      expect(impMsgs[1], contains('Room No. 305'));
    });

    test('CuimsMohaliAdapter routes login, OCR retry, Attendance GetReport, Marks dropdown & error guard via CuimsBrowserTransport', () async {
      final fake = _FakeBrowserTransport();
      final zeroLimiter = AspxPageRateLimiter(
        minGapMs: 0,
        jitterMs: 0,
        windowMs: 0,
        maxPerWindow: 99,
      );
      final adapter = CuimsMohaliAdapter(
        browserTransport: fake,
        pageRateLimiter: zeroLimiter,
      );

      var solverCalls = 0;
      final loginRes = await adapter.login(
        const PortalCredentials(uid: 'TESTUID1', password: 'pw'),
        captchaSolver: _FnCaptchaSolver((challenge) async {
          solverCalls++;
          // First attempt returns wrong text; second attempt returns valid text.
          return solverCalls == 1 ? 'BAD1' : 'GOOD';
        }),
      );
      expect(loginRes.isOk, isTrue);
      expect(solverCalls, 2);
      expect(fake.step2Submits, ['BAD1', 'GOOD']);
      expect(adapter.exportCookiesJson(), contains('ASP.NET_SessionId'));

      final attRes = await adapter.fetchAttendance();
      expect(attRes.isOk, isTrue);
      expect(attRes.dataOrNull, hasLength(3));
      expect(attRes.dataOrNull!.first.encryptCode, 'ENC_OS_01');

      final marksRes = await adapter.fetchMarks();
      expect(marksRes.isOk, isTrue);
      expect(marksRes.dataOrNull, hasLength(1));
      expect(fake.selectedDropdownValues, contains('26271'));

      fake.nextPageError = true;
      final errRes = await adapter.fetchTimetable();
      expect(errRes.isErr, isTrue);
      expect(errRes.failureOrNull?.code, PortalErrorCode.portalDown);
    });
  });
}

class _FnCaptchaSolver implements CaptchaSolver {
  _FnCaptchaSolver(this._fn);
  final Future<String?> Function(CaptchaChallenge) _fn;

  @override
  Future<String?> solve(CaptchaChallenge challenge) => _fn(challenge);
}

class _FakeBrowserTransport implements CuimsBrowserTransport {
  _FakeBrowserTransport({
    this.onPageOrPostback,
    this.failDateSheetOnce = false,
  });

  final void Function()? onPageOrPostback;
  bool failDateSheetOnce;
  final List<String> step2Submits = [];
  final List<String> selectedDropdownValues = [];
  final List<String> webMethodPaths = [];
  bool nextPageError = false;
  final Uint8List _dummyPng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0, 0, 0, 0]);

  @override
  Future<BrowserStep1Result> startLoginStep1(String uid) async => BrowserStep1Result(
        ok: true,
        captchaBytes: _dummyPng,
        step2Url: 'https://students.cuchd.in/Login.aspx?identifier1=x&identifier2=y',
        html: '<html><body><img id="imgCaptcha"/></body></html>',
      );

  @override
  Future<Uint8List?> reloadCaptcha() async => _dummyPng;

  @override
  Future<BrowserStep2Result> submitLoginStep2({
    required String password,
    required String captchaText,
  }) async {
    step2Submits.add(captchaText);
    if (captchaText != 'GOOD') {
      return BrowserStep2Result(
        ok: false,
        errorCode: 'captchaRejected',
        message: 'Invalid CAPTCHA',
        captchaBytes: _dummyPng,
      );
    }
    return const BrowserStep2Result(
      ok: true,
      finalUrl: 'https://students.cuchd.in/StudentHome.aspx',
      html: '<html><body><a class="a-uims-nav" href="/frmMyTimeTable.aspx">My Time Table</a></body></html>',
      cookieHeader: 'ASP.NET_SessionId=FAKE24CHARSESSIONID12345; UIMSLoginCookie12/28/2026=FAKEVAL',
    );
  }

  @override
  Future<BrowserPageResult> fetchPage(
    String path, {
    String? waitForSelector,
    int extraWaitMs = 0,
  }) async {
    onPageOrPostback?.call();
    if (failDateSheetOnce && path.contains('Datesheet')) {
      failDateSheetOnce = false;
      return const BrowserPageResult(
        ok: true,
        finalUrl: 'https://students.cuchd.in/error.html',
        html: '<html><head><title>UIMS Error</title></head><body>Whoops, Something broke!</body></html>',
      );
    }
    if (nextPageError) {
      nextPageError = false;
      return const BrowserPageResult(
        ok: true,
        finalUrl: 'https://students.cuchd.in/error.html',
        html: '<html><head><title>UIMS Error</title></head><body>Whoops, Something broke!</body></html>',
      );
    }
    if (path.contains('AttendanceSummary')) {
      return BrowserPageResult(
        ok: true,
        finalUrl: 'https://students.cuchd.in$path',
        html: File('test/fixtures/attendance_init.html').readAsStringSync(),
      );
    }
    if (path.contains('frmStudentMarksView')) {
      return BrowserPageResult(
        ok: true,
        finalUrl: 'https://students.cuchd.in$path',
        html: '''
          <html><body>
            <select id="ContentPlaceHolder1_wucStudentMarksView_ddlCAndPSession">
              <option selected="selected" value="26272">CurrentSession-26272</option>
              <option value="26271">PreviousSession-26271</option>
            </select>
            <div id="accordion"><p>No Record Found till date.</p></div>
          </body></html>
        ''',
      );
    }
    return BrowserPageResult(
      ok: true,
      finalUrl: 'https://students.cuchd.in$path',
      html: '<html><body>ok</body></html>',
    );
  }

  @override
  Future<BrowserWebMethodResult> postWebMethod(String path, String jsonBody) async {
    webMethodPaths.add(path);
    if (path.contains('GetFullReport')) {
      return BrowserWebMethodResult(
        ok: true,
        statusCode: 200,
        body: File('test/fixtures/attendance_getfullreport.json').readAsStringSync(),
        finalUrl: 'https://students.cuchd.in$path',
      );
    }
    if (path.contains('GetReport')) {
      return BrowserWebMethodResult(
        ok: true,
        statusCode: 200,
        body: File('test/fixtures/attendance_getreport.json').readAsStringSync(),
        finalUrl: 'https://students.cuchd.in$path',
      );
    }
    return BrowserWebMethodResult(
      ok: true,
      statusCode: 200,
      body: '{"d":"0@@0"}',
      finalUrl: 'https://students.cuchd.in$path',
    );
  }

  @override
  Future<BrowserWebMethodResult> postForm(String path, String formBody) async {
    onPageOrPostback?.call();
    return BrowserWebMethodResult(
      ok: true,
      statusCode: 200,
      body: '<html><body>No Record Found</body></html>',
      finalUrl: 'https://students.cuchd.in$path',
    );
  }

  @override
  Future<BrowserPageResult> selectDropdownAndWait({
    required String selectCss,
    required String optionValue,
    int waitMs = 2500,
  }) async {
    onPageOrPostback?.call();
    selectedDropdownValues.add(optionValue);
    return const BrowserPageResult(
      ok: true,
      finalUrl: 'https://students.cuchd.in/frmStudentMarksView.aspx',
      html: '''
        <html><body>
          <div id="accordion">
            <h3>Operating Systems (23CSH-312)</h3>
            <div><table>
              <tr><th>Exam Description</th><th>Max. Marks</th><th>Marks Obtd.</th></tr>
              <tr><td>MST-1 Hybrid</td><td>20</td><td>18</td></tr>
            </table></div>
          </div>
        </body></html>
      ''',
    );
  }

  @override
  Future<BrowserBinaryResult> fetchBinary(String path) async =>
      BrowserBinaryResult(ok: true, statusCode: 200, bytes: _dummyPng);

  @override
  Future<BrowserBinaryResult> downloadLecturePlanPdf({
    required String courseCode,
    String eventTarget = '',
    String eventArg = '',
  }) async =>
      BrowserBinaryResult(
        ok: true,
        statusCode: 200,
        bytes: Uint8List.fromList([
          ...('%PDF-1.4\n'.codeUnits),
          ...List<int>.filled(120, 0x20),
        ]),
      );

  @override
  Future<void> hydrateCookies(String cookieHeader) async {}

  @override
  Future<String> getCookies() async => '';

  @override
  Future<void> clearSession() async {}
}
