import 'dart:convert';
import 'package:cu_pulse/core/services/widget_deep_link.dart';
import 'package:cu_pulse/core/services/widget_snapshot_builder.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/contacts/campus_contacts_models.dart';
import 'package:cu_pulse/features/mess/mess_menu_models.dart';
import 'package:cu_pulse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart' hide DayMessMenu;

class _TestAppController extends AppController {
  _TestAppController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  void runPostBootTasks() {}

  @override
  Future<void> refreshMessMenu({bool forceRefresh = false}) async {}

  @override
  Future<void> refreshCampusContacts({bool forceRefresh = false}) async {}

  @override
  Future<void> updatePreferences(AppPreferences next) async {
    state = state.copyWith(preferences: next);
  }
}

AcademicSnapshot _sampleSnapshot({
  List<SubjectAttendance>? attendance,
  List<TimetableSlot>? timetable,
  List<ExamScheduleEntry>? dateSheet,
  HostelInfo? hostel,
}) =>
    AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 30, 10, 0),
      profile: const StudentProfile(uid: '23BCS00001', name: 'Sample User'),
      attendance: attendance ??
          const [
            SubjectAttendance(
              subjectCode: '24CSH-301',
              subjectName: 'Operating Systems',
              delivered: 20,
              attended: 17,
            ),
            SubjectAttendance(
              subjectCode: '24CST-302',
              subjectName: 'Security Fundamentals',
              delivered: 10,
              attended: 6,
            ),
          ],
      timetable: timetable ??
          const [
            TimetableSlot(
              dayOfWeek: 'Wed',
              startTime: '11:10',
              endTime: '12:00',
              subjectCode: '24CSH-301',
              subjectName: 'Operating Systems',
              room: 'C1-208-A',
            ),
            TimetableSlot(
              dayOfWeek: 'Wed',
              startTime: '12:00',
              endTime: '12:50',
              subjectCode: '24CST-302',
              subjectName: 'Security Fundamentals',
              room: 'C1-209-B',
            ),
            TimetableSlot(
              dayOfWeek: 'Thu',
              startTime: '09:30',
              endTime: '10:20',
              subjectCode: '24CSH-301',
              subjectName: 'Operating Systems',
              room: 'C1-208-A',
            ),
          ],
      dateSheet: dateSheet ??
          const [
            ExamScheduleEntry(
              subjectCode: '24SMT-201',
              subjectName: 'PROBABILITY AND STATISTICS',
              date: '31 Dec 2026',
              timeSlot: '01:30 PM - 04:30 PM',
              room: 'Block B4',
              seatNo: '30',
              category: 'Final',
            ),
          ],
      hostel: hostel ??
          const HostelInfo(
            isAllocated: true,
            hostelName: 'Zakir',
            messName: 'Main Mess',
          ),
    );

WeeklyMessMenu _sampleMessMenu() => const WeeklyMessMenu(
      version: 1,
      weekOf: '2026-12-28',
      days: {
        'wednesday': DayMessMenu(
          breakfast: MealMenuItem(unified: 'Aloo Paratha, Curd, Tea'),
          lunch: MealMenuItem(unified: 'Rajma, Rice, Roti'),
          snacks: MealMenuItem(
            boys: 'Samosa, Tea',
            girls: 'Bread Pakora, Tea',
          ),
          dinner: MealMenuItem(unified: 'Paneer Butter Masala, Naan'),
        ),
        'thursday': DayMessMenu(
          breakfast: MealMenuItem(unified: 'Idli Sambar, Chutney'),
        ),
      },
    );

void main() {
  group('WidgetSnapshotBuilder', () {
    test('signed-out payload contains zero student data', () {
      final raw = WidgetSnapshotBuilder.buildJson(
        snapshot: null,
        prefs: const AppPreferences(),
        now: DateTime(2026, 12, 30, 10, 0),
      );
      final map = jsonDecode(raw) as Map<String, dynamic>;
      expect(map['signedIn'], isFalse);
      expect(map.containsKey('schedule'), isFalse);
      expect(map.containsKey('attendance'), isFalse);
      expect(map.containsKey('exams'), isFalse);
      expect(map.containsKey('mess'), isFalse);
    });

    test('builds 7-day rolling schedule, tomorrow slots, and upcoming exam metadata', () {
      final now = DateTime(2026, 12, 30, 10, 0); // Wednesday
      final map = WidgetSnapshotBuilder.buildMap(
        snapshot: _sampleSnapshot(),
        prefs: const AppPreferences(stayMode: 'boys'),
        messMenu: _sampleMessMenu(),
        importantMessages: const [
          'Exam seating notice: 24SMT-201 on 31 Dec 2026 in Room 305 Block B4',
        ],
        now: now,
      );

      expect(map['signedIn'], isTrue);
      expect(map['examWindowHours'], 72);

      final schedDays = (map['schedule'] as Map)['days'] as Map;
      expect(schedDays.length, WidgetSnapshotBuilder.rollingDays);
      final wed = schedDays['2026-12-30'] as List;
      final thu = schedDays['2026-12-31'] as List;
      expect(wed.length, 2);
      expect((wed.first as Map)['subject'], 'Operating Systems');
      expect((wed.first as Map)['startLabel'], '11:10 AM');
      expect(thu.length, 1);
      expect((thu.first as Map)['startLabel'], '9:30 AM');

      final exams = map['exams'] as List;
      expect(exams.length, 1);
      final ex = exams.first as Map;
      expect(ex['subject'], 'Probability and Statistics');
      expect(ex['block'], 'B4');
      expect(ex['slot'], '30');
      expect(ex['mode'], 'Offline');
      expect(ex['room'], 'Room 305');
      expect(ex['timeLabel'], '1:30 PM');

      final att = map['attendance'] as Map;
      expect(att['hasClasses'], isTrue);
      expect(att['privacyMasked'], isFalse);
      expect(att['overallRounded'], 77); // 23/30 = 76.67%
      expect(att['safeCount'], 1);
      expect(att['shortCount'], 1);
    });

    test('filters split Boys/Girls mess snacks and includes tomorrow Breakfast', () {
      final now = DateTime(2026, 12, 30, 22, 0); // 10:00 PM Wednesday
      final boysMap = WidgetSnapshotBuilder.buildMap(
        snapshot: _sampleSnapshot(),
        prefs: const AppPreferences(stayMode: 'boys'),
        messMenu: _sampleMessMenu(),
        now: now,
      );
      final girlsMap = WidgetSnapshotBuilder.buildMap(
        snapshot: _sampleSnapshot(),
        prefs: const AppPreferences(stayMode: 'girls'),
        messMenu: _sampleMessMenu(),
        now: now,
      );

      final boysWed = ((boysMap['mess'] as Map)['days'] as Map)['2026-12-30'] as List;
      final girlsWed = ((girlsMap['mess'] as Map)['days'] as Map)['2026-12-30'] as List;
      expect(boysWed.firstWhere((m) => (m as Map)['key'] == 'snacks')['dishes'], 'Samosa, Tea');
      expect(girlsWed.firstWhere((m) => (m as Map)['key'] == 'snacks')['dishes'], 'Bread Pakora, Tea');

      final thuMeals = ((boysMap['mess'] as Map)['days'] as Map)['2026-12-31'] as List;
      expect(thuMeals.first['name'], 'Breakfast');
      expect(thuMeals.first['dishes'], 'Idli Sambar, Chutney');
    });

    test('handles 0/0 new-semester attendance, hidden subjects, and 24h formatting', () {
      final map = WidgetSnapshotBuilder.buildMap(
        snapshot: _sampleSnapshot(
          attendance: const [
            SubjectAttendance(
              subjectCode: '24CSH-301',
              subjectName: 'Operating Systems',
              delivered: 0,
              attended: 0,
            ),
          ],
        ),
        prefs: const AppPreferences(use24HourTime: true),
        now: DateTime(2026, 12, 30, 10, 0),
      );
      final att = map['attendance'] as Map;
      expect(att['hasClasses'], isFalse);
      expect(att['overallLabel'], '0%');
      expect(att['safeCount'], 0);
      expect(att['shortCount'], 0);

      final exam = (map['exams'] as List).first as Map;
      expect(exam['timeLabel'], '13:30');
    });

    test('privacy masking redacts exact attendance values and counts from snapshot JSON', () {
      final map = WidgetSnapshotBuilder.buildMap(
        snapshot: _sampleSnapshot(),
        prefs: const AppPreferences(hideCgpa: true),
        now: DateTime(2026, 12, 30, 10, 0),
      );
      final att = map['attendance'] as Map;
      expect(att['privacyMasked'], isTrue);
      expect(att['overallLabel'], '••%');
      expect(att['overallPercent'], isNull);
      expect(att['overallRounded'], isNull);
      expect(att['safeCount'], 0);
      expect(att['shortCount'], 0);
    });
  });

  group('WidgetDeepLink', () {
    test('parses all unify:// routes cleanly and maps digital-id to /profile', () {
      expect(WidgetDeepLink.parse('unify://mess-qr'), WidgetDeepLinkTarget.messQr);
      expect(WidgetDeepLink.parse('unify://mess-menu'), WidgetDeepLinkTarget.messMenu);
      expect(WidgetDeepLink.parse('unify://digital-id'), WidgetDeepLinkTarget.digitalId);
      expect(WidgetDeepLink.parse('unify://timetable'), WidgetDeepLinkTarget.timetable);
      expect(WidgetDeepLink.parse('unify://datesheet'), WidgetDeepLinkTarget.datesheet);
      expect(WidgetDeepLink.parse('unify://attendance'), WidgetDeepLinkTarget.attendance);
      expect(
        WidgetDeepLink.parse('UNIFY://MESS-QR?homeWidget=true'),
        WidgetDeepLinkTarget.messQr,
      );
      expect(WidgetDeepLink.parse('unify:///datesheet'), WidgetDeepLinkTarget.datesheet);
      expect(WidgetDeepLink.routeFor(WidgetDeepLinkTarget.digitalId), '/profile');
      expect(WidgetDeepLink.routeFor(WidgetDeepLinkTarget.datesheet), '/datesheet');
      expect(WidgetDeepLink.routeFor(WidgetDeepLinkTarget.timetable), '/timetable');
      expect(WidgetDeepLink.routeFor(WidgetDeepLinkTarget.attendance), '/attendance');
      expect(WidgetDeepLink.parse('https://example.com/mess-qr'), isNull);
      expect(WidgetDeepLink.parse('unify://unknown-route'), isNull);
    });
  });

  testWidgets('Home top-right shortcut opens Campus Contacts while Academics retains privacy eye', (tester) async {
    final ctrl = _TestAppController(
      AppState(
        isInitialized: true,
        snapshot: _sampleSnapshot(),
        preferences: const AppPreferences(stayMode: 'boys'),
        campusContacts: const CampusContactsDirectory(
          schemaVersion: 1,
          lastVerified: '2026-12',
          helplineIvr: [],
          infoDesks: [],
          contacts: [
            CampusContact(
              id: 'sos-1',
              title: 'Security Control Room',
              category: CampusContactCategory.emergency,
              phones: ['1800-000-0000'],
              hours: '24×7',
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Home has Campus Contacts shortcut and zero privacy eye toggle.
    expect(find.byTooltip('Campus Contacts'), findsOneWidget);
    expect(find.byIcon(Icons.support_agent_rounded), findsOneWidget);
    expect(find.byIcon(Icons.visibility_outlined), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);

    // Tap Campus Contacts -> navigates directly to /contacts.
    await tester.tap(find.byTooltip('Campus Contacts'));
    await tester.pumpAndSettle();
    expect(find.text('Campus Contacts'), findsOneWidget);

    // Pop back to Home, switch to Academics -> privacy eye toggle still intact!
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Academics'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byTooltip('Hide CGPA (Privacy)'), findsOneWidget);
  });
}
