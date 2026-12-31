import 'dart:convert';
import 'dart:io';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/academic_calendar_engine.dart';
import 'package:cu_pulse/core/services/remote_config_service.dart';
import 'package:cu_pulse/core/services/widget_deep_link.dart';
import 'package:cu_pulse/core/services/widget_snapshot_builder.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/calendar/academic_calendar_page.dart';
import 'package:cu_pulse/features/campus/more_hub_page.dart';
import 'package:cu_pulse/features/dashboard/home_context_resolver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

class _TestCalendarController extends AppController {
  _TestCalendarController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  void runPostBootTasks() {}

  @override
  Future<void> refreshRemoteConfig({bool force = false}) async {}

  @override
  Future<void> refreshMessMenu({bool forceRefresh = false}) async {}

  @override
  Future<void> refreshCampusContacts({bool forceRefresh = false}) async {}
}

AcademicCalendar _loadBundledEven2027() {
  final raw = File('assets/academic_calendar.json').readAsStringSync();
  final cal = AcademicCalendar.tryParse(raw);
  assert(cal != null && cal.isValid);
  return cal!;
}

AcademicSnapshot _makeMinimalSnapshot() {
  return AcademicSnapshot(
    portalId: 'cuims_mohali',
    fetchedAt: DateTime(2027, 1, 8, 9),
    profile: const StudentProfile(
      uid: 'TEST001',
      name: 'Test Student',
      program: 'B.E. CSE',
      semester: '4',
    ),
    attendance: const [
      SubjectAttendance(
        subjectCode: 'CS101',
        subjectName: 'Data Structures',
        type: 'LEC',
        delivered: 10,
        attended: 8,
      ),
    ],
    timetable: const [
      TimetableSlot(
        dayOfWeek: 'Mon',
        startTime: '09:30',
        endTime: '10:20',
        subjectCode: 'CS101',
        subjectName: 'Data Structures',
        room: 'C1-101',
        sessionType: 'LEC',
      ),
      TimetableSlot(
        dayOfWeek: 'Tue',
        startTime: '11:20',
        endTime: '12:10',
        subjectCode: 'MA102',
        subjectName: 'Discrete Math',
        room: 'B1-202',
        sessionType: 'LEC',
      ),
    ],
  );
}

void main() {
  late AcademicCalendar even2027;
  late AcademicCalendarEngine engine;

  setUpAll(() {
    even2027 = _loadBundledEven2027();
    engine = AcademicCalendarEngine(even2027);
  });

  group('AcademicCalendarEngine', () {
    test('detects holidays and returns null for regular days', () {
      final republic = engine.holidayOn(DateTime(2027, 1, 26));
      expect(republic, isNotNull);
      expect(republic!.title, 'Republic Day');
      expect(engine.effectiveTimetableWeekday(DateTime(2027, 1, 26)), isNull);

      final goodFriday = engine.holidayOn(DateTime(2027, 3, 26));
      expect(goodFriday?.title, 'Good Friday');

      expect(engine.holidayOn(DateTime(2027, 1, 27)), isNull);
    });

    test('maps working Saturdays to their swapped weekday', () {
      final jan9 = DateTime(2027, 1, 9); // Saturday -> Monday (1)
      expect(jan9.weekday, DateTime.saturday);
      expect(engine.workingSaturdayFor(jan9)?.followsWeekday, 1);
      expect(engine.effectiveTimetableWeekday(jan9), 1);

      final jan30 = DateTime(2027, 1, 30); // Saturday -> Tuesday (2)
      expect(engine.effectiveTimetableWeekday(jan30), 2);

      final apr3 = DateTime(2027, 4, 3); // Saturday -> Friday (5)
      expect(engine.effectiveTimetableWeekday(apr3), 5);

      // Normal weekday stays unchanged
      expect(engine.effectiveTimetableWeekday(DateTime(2027, 1, 6)), DateTime.wednesday);
    });

    test('detects long weekends accurately', () {
      final republic = engine.holidayOn(DateTime(2027, 1, 26))!; // Tuesday
      final eid = engine.holidayOn(DateTime(2027, 3, 10))!; // Wednesday
      final goodFriday = engine.holidayOn(DateTime(2027, 3, 26))!; // Friday
      final mahavir = engine.holidayOn(DateTime(2027, 4, 19))!; // Monday

      expect(engine.isLongWeekendFor(republic), isFalse);
      expect(engine.isLongWeekendFor(eid), isFalse);
      expect(engine.isLongWeekendFor(goodFriday), isTrue);
      expect(engine.isLongWeekendFor(mahavir), isTrue);

      // Adjacent holidays (Thu + Fri) => long weekend
      final adjCal = AcademicCalendar.fromJson({
        'semester': 'Test',
        'session': '2026-27',
        'updatedAt': '2026-12-31',
        'events': [
          {'id': 'h1', 'date': '2027-02-11', 'title': 'Thu Hol', 'type': 'holiday'},
          {'id': 'h2', 'date': '2027-02-12', 'title': 'Fri Hol', 'type': 'holiday'},
        ],
      });
      final adjEngine = AcademicCalendarEngine(adjCal);
      expect(adjEngine.isLongWeekendFor(adjEngine.holidayOn(DateTime(2027, 2, 11))!), isTrue);
    });

    test('computes nextHoliday and nextExam countdowns accurately', () {
      final dec31 = DateTime(2026, 12, 31, 20, 0);
      final nextHol = engine.nextHoliday(dec31);
      expect(nextHol, isNotNull);
      expect(nextHol!.event.title, 'Republic Day');
      expect(nextHol.daysRemaining, 26);
      expect(nextHol.isLongWeekend, isFalse);

      final nextEx = engine.nextExam(dec31);
      expect(nextEx, isNotNull);
      expect(nextEx!.event.title, 'In-Semester Test 1 (IST-1)');
      expect(nextEx.daysRemaining, 39);
      expect(nextEx.isOngoing, isFalse);

      // Ongoing IST-1 window
      final duringIst = DateTime(2027, 2, 10);
      final activeEx = engine.nextExam(duringIst);
      expect(activeEx!.event.id, 'ist-1');
      expect(activeEx.isOngoing, isTrue);
      expect(activeEx.daysRemaining, 0);

      // After Good Friday is next from March 24 => Long Weekend!
      final march24 = DateTime(2027, 3, 24);
      final nextGoodFri = engine.nextHoliday(march24);
      expect(nextGoodFri!.event.title, 'Good Friday');
      expect(nextGoodFri.daysRemaining, 2);
      expect(nextGoodFri.isLongWeekend, isTrue);

      // After semester end returns null
      expect(engine.nextHoliday(DateTime(2027, 7, 1)), isNull);
      expect(engine.nextExam(DateTime(2027, 7, 1)), isNull);
    });
  });

  group('RemoteConfigDataResolver academic_calendar_json fallback chain', () {
    const validRc = '''
    {"semester":"RC Sem","session":"2026-27","updatedAt":"2027-01-01","events":[{"id":"rc-1","date":"2027-01-20","title":"RC Holiday","type":"holiday"}]}
    ''';
    const validBundled = '''
    {"semester":"Bundled Sem","session":"2026-27","updatedAt":"2026-12-31","events":[{"id":"b-1","date":"2027-01-26","title":"Republic Day","type":"holiday"}]}
    ''';

    test('prefers valid Remote Config over cache and bundled asset', () {
      final res = RemoteConfigDataResolver.resolveAcademicCalendar(
        remoteConfigRaw: validRc,
        cachedJson: {
          'semester': 'Cache Sem',
          'session': '2026-27',
          'updatedAt': '2026-12-31',
          'events': [
            {'id': 'c-1', 'date': '2027-01-25', 'title': 'Cached Hol', 'type': 'holiday'},
          ],
        },
        bundledAssetRaw: validBundled,
      );
      expect(res, isNotNull);
      expect(res!.source, 'remote_config');
      expect(res.calendar.semester, 'RC Sem');
    });

    test('falls back to cache then bundled when Remote Config is malformed', () {
      final fromCache = RemoteConfigDataResolver.resolveAcademicCalendar(
        remoteConfigRaw: '{bad-json',
        cachedJson: {
          'semester': 'Cache Sem',
          'session': '2026-27',
          'updatedAt': '2026-12-31',
          'events': [
            {'id': 'c-1', 'date': '2027-01-25', 'title': 'Cached Hol', 'type': 'holiday'},
          ],
        },
        bundledAssetRaw: validBundled,
      );
      expect(fromCache!.source, 'cache');
      expect(fromCache.calendar.semester, 'Cache Sem');

      final fromBundled = RemoteConfigDataResolver.resolveAcademicCalendar(
        remoteConfigRaw: '',
        cachedJson: null,
        bundledAssetRaw: validBundled,
      );
      expect(fromBundled!.source, 'bundled');
      expect(fromBundled.calendar.events.first.title, 'Republic Day');
    });
  });

  group('HomeContextResolver & WidgetSnapshotBuilder integration', () {
    test('holiday shows Campus Holiday and suppresses regular classes', () {
      final snap = _makeMinimalSnapshot();
      final holidayMorning = DateTime(2027, 1, 26, 9, 45);
      final cards = HomeContextResolver.resolve(
        now: holidayMorning,
        timetableEntries: snap.timetable,
        attendanceSubjects: snap.attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'dayScholar'),
        hasHostelMess: false,
        academicCalendar: even2027,
      );
      expect(cards.first.cardId, 'holiday');
      expect(cards.first.title, 'Campus Holiday · Republic Day');

      final widgetMap = WidgetSnapshotBuilder.buildMap(
        snapshot: snap,
        prefs: const AppPreferences(stayMode: 'dayScholar'),
        academicCalendar: even2027,
        now: holidayMorning,
      );
      final sched = widgetMap['schedule'] as Map<String, dynamic>;
      final days = sched['days'] as Map<String, dynamic>;
      final holidays = sched['holidays'] as Map<String, dynamic>;
      expect(days['2027-01-26'], isEmpty);
      expect(holidays['2027-01-26'], 'Republic Day');
    });

    test('working Saturday loads Monday timetable with subtle swap pill', () {
      final snap = _makeMinimalSnapshot();
      final workSat = DateTime(2027, 1, 9, 9, 45); // Mon 09:30–10:20 Data Structures
      final cards = HomeContextResolver.resolve(
        now: workSat,
        timetableEntries: snap.timetable,
        attendanceSubjects: snap.attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'dayScholar'),
        hasHostelMess: false,
        academicCalendar: even2027,
      );
      expect(cards.first.title, 'Data Structures');
      expect(cards.first.contextPill, 'Working Saturday · Follows Monday');

      final decoded = jsonDecode(
        WidgetSnapshotBuilder.buildJson(
          snapshot: snap,
          prefs: const AppPreferences(stayMode: 'dayScholar'),
          academicCalendar: even2027,
          now: DateTime(2027, 1, 8, 9, 0),
        ),
      ) as Map<String, dynamic>;
      final sched = decoded['schedule'] as Map<String, dynamic>;
      final days = sched['days'] as Map<String, dynamic>;
      final ws = sched['workingSaturdays'] as Map<String, dynamic>;
      final satSlots = days['2027-01-09'] as List<dynamic>;
      expect(satSlots, hasLength(1));
      expect((satSlots.first as Map<String, dynamic>)['subject'], 'Data Structures');
      expect(ws['2027-01-09'], 'Working Saturday · Follows Monday');
    });

    test('WidgetDeepLink parses unify://calendar cleanly', () {
      final target = WidgetDeepLink.parse('unify://calendar');
      expect(target, WidgetDeepLinkTarget.calendar);
      expect(WidgetDeepLink.routeFor(target!), '/calendar');
    });
  });

  group('AcademicCalendarPage & MoreHubPage widget tests', () {
    testWidgets('/calendar renders countdown hero, filter chips, and filters events',
        (tester) async {
      final initial = AppState(
        isInitialized: true,
        academicCalendar: even2027,
        snapshot: _makeMinimalSnapshot(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith(
              (_) => _TestCalendarController(initial),
            ),
          ],
          child: MaterialApp(
            theme: CuTheme.amoled(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: AcademicCalendarPage(
                nowOverride: DateTime(2027, 3, 24),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Academic Calendar'), findsOneWidget);
      expect(find.text('NEXT HOLIDAY'), findsOneWidget);
      expect(find.text('NEXT EXAM'), findsOneWidget);
      expect(find.text('Good Friday'), findsWidgets);
      expect(find.text('Long Weekend'), findsWidgets);

      for (final label in ['All', 'Holidays', 'Exams', 'Working Sat', 'Events']) {
        expect(find.text(label), findsWidgets);
      }

      await tester.tap(find.text('Working Sat').first);
      await tester.pumpAndSettle();
      expect(find.text('Working Saturday (Monday Timetable)'), findsOneWidget);
      expect(find.text('Republic Day'), findsNothing);
    });

    testWidgets('MoreHubPage renders Academic Calendar row with live holiday pill',
        (tester) async {
      final initial = AppState(
        isInitialized: true,
        academicCalendar: even2027,
        snapshot: _makeMinimalSnapshot(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appControllerProvider.overrideWith(
              (_) => _TestCalendarController(initial),
            ),
          ],
          child: MaterialApp(
            theme: CuTheme.dark(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(390, 844),
                disableAnimations: true,
              ),
              child: MoreHubPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Academic Calendar'), findsOneWidget);
      expect(find.textContaining('·'), findsWidgets);
    });
  });
}
