import 'dart:typed_data';
import 'package:portal_engine/portal_engine.dart';
import 'package:test/test.dart';

class _StubBrowserTransport implements CuimsBrowserTransport {
  int fetchPageCalls = 0;

  @override
  Future<BrowserStep1Result> startLoginStep1(String uid) async =>
      const BrowserStep1Result(ok: false);

  @override
  Future<Uint8List?> reloadCaptcha() async => null;

  @override
  Future<BrowserStep2Result> submitLoginStep2({
    required String password,
    required String captchaText,
  }) async =>
      const BrowserStep2Result(ok: false);

  @override
  Future<BrowserPageResult> fetchPage(
    String path, {
    String? waitForSelector,
    int extraWaitMs = 0,
  }) async {
    fetchPageCalls++;
    return const BrowserPageResult(
      ok: true,
      finalUrl: 'https://students.cuchd.in/StudentHome.aspx',
      html: '<html><body><a class="a-uims-nav" href="/x">Home</a></body></html>',
    );
  }

  @override
  Future<BrowserWebMethodResult> postWebMethod(
    String path,
    String jsonBody,
  ) async =>
      const BrowserWebMethodResult(ok: false, statusCode: 401, body: '');

  @override
  Future<BrowserWebMethodResult> postForm(
    String path,
    String formBody,
  ) async =>
      const BrowserWebMethodResult(ok: false, statusCode: 401, body: '');

  @override
  Future<BrowserPageResult> selectDropdownAndWait({
    required String selectCss,
    required String optionValue,
    int waitMs = 2500,
  }) async =>
      const BrowserPageResult(ok: false);

  @override
  Future<BrowserBinaryResult> fetchBinary(String path) async =>
      const BrowserBinaryResult(ok: false);

  @override
  Future<BrowserBinaryResult> downloadLecturePlanPdf({
    required String courseCode,
    String eventTarget = '',
    String eventArg = '',
  }) async =>
      const BrowserBinaryResult(ok: false);

  @override
  Future<void> hydrateCookies(String cookieHeader) async {}

  @override
  Future<String> getCookies() async => '';

  @override
  Future<void> clearSession() async {}
}

void main() {
  group('IcsExporter Pass A fixes', () {
    test('parses CUIMS dates strictly, formats Block/Slot/Room, and uses Unify headers', () {
      const exams = [
        ExamScheduleEntry(
          subjectCode: '23CSH-312',
          subjectName: 'Operating Systems',
          date: '10 Dec 2026',
          timeSlot: '01:30 PM - 03:00 PM',
          room: 'Block B4',
          seatNo: '30',
          category: 'Final',
        ),
        ExamScheduleEntry(
          subjectCode: '23CSH-314',
          subjectName: 'Database Systems',
          date: '08 Dec\n2026',
          timeSlot: '09:30 - 11:00',
          room: 'C1',
          seatNo: '12',
          category: 'MST-1 · Reappear',
        ),
        ExamScheduleEntry(
          subjectCode: '23CSH-999',
          subjectName: 'Invalid Rollover',
          date: '31 Feb 2026',
          timeSlot: '09:30 - 11:00',
          room: 'B1',
        ),
      ];

      final ics = IcsExporter.exportDateSheet(
        exams,
        resolvedLocations: const {
          '23CSH312': (block: 'Block B4', roomLabel: 'Room 305'),
        },
      );

      expect(ics, contains('PRODID:-//Unify//Exam Schedule//EN'));
      expect(ics, contains('X-WR-CALNAME:Unify Exams'));
      expect(ics, contains('@unify.local'));
      expect(ics, isNot(contains('CU Pulse')));
      expect(ics, isNot(contains('cupulse.local')));
      expect(ics, isNot(contains('Seat ')));

      expect(ics, contains('DTSTART:20261210T133000'));
      expect(ics, contains('DTEND:20261210T150000'));
      expect(ics, contains('LOCATION:Block B4 · Room 305'));
      expect(ics, contains('SUMMARY:Final: Operating Systems'));
      expect(ics, contains('Slot 30'));

      expect(ics, contains('DTSTART:20261208T093000'));
      expect(ics, contains('LOCATION:Block C1 · Room: TBA'));
      expect(ics, contains('Slot 12'));

      // Invalid calendar rollover date is skipped instead of becoming March 3 or today.
      expect(ics, isNot(contains('Invalid Rollover')));
      expect(IcsExporter.parseExamDate('31 Feb 2026'), isNull);
    });

    test('exportTimetable emits Unify headers and UIDs', () {
      final ics = IcsExporter.exportTimetable(const [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '09:30',
          endTime: '10:20',
          subjectCode: '23CSH-312',
          subjectName: 'OS',
          room: 'B1-101',
        ),
      ]);
      expect(ics, contains('PRODID:-//Unify//Academic Manager//EN'));
      expect(ics, contains('X-WR-CALNAME:Unify Timetable'));
      expect(ics, contains('UID:unify-tt-0-23CSH-312@unify.local'));
    });
  });

  group('CuimsMohaliAdapter hasValidSession rate limiter', () {
    test('paces StudentHome fallback through AspxPageRateLimiter', () async {
      var now = DateTime(2026, 12, 29, 10, 0, 0);
      final sleeps = <Duration>[];
      final limiter = AspxPageRateLimiter(
        minGapMs: 4200,
        jitterMs: 0,
        windowMs: 9500,
        maxPerWindow: 2,
        clock: () => now,
        sleeper: (d) async {
          sleeps.add(d);
          now = now.add(d);
        },
      );
      final bt = _StubBrowserTransport();
      final adapter = CuimsMohaliAdapter(
        browserTransport: bt,
        pageRateLimiter: limiter,
      );

      expect(await adapter.hasValidSession(), isTrue);
      now = now.add(const Duration(seconds: 1));
      expect(await adapter.hasValidSession(), isTrue);
      expect(bt.fetchPageCalls, 2);
      expect(sleeps, isNotEmpty);
      expect(sleeps.first.inMilliseconds, greaterThanOrEqualTo(3200));
    });
  });
}
