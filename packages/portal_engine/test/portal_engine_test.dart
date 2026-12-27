import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:test/test.dart';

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

  group('DemoPortalAdapter', () {
    test('returns rich full snapshot with at-risk and safe subjects', () async {
      final adapter = DemoPortalAdapter();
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
}
