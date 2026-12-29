import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/notification_service.dart';
import 'package:cu_pulse/core/services/smart_alert_engine.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

class _NotifSettingsController extends AppController {
  _NotifSettingsController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  Future<void> updatePreferences(AppPreferences prefs) async {
    state = state.copyWith(preferences: prefs);
  }
}

AcademicSnapshot _snap({
  List<SubjectAttendance> attendance = const [],
  List<SubjectMarks> marks = const [],
  List<SemesterResult> results = const [],
  List<NoticeItem> notices = const [],
  FeeSummary? feeSummary,
}) =>
    AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 29, 12, 0),
      profile: const StudentProfile(uid: '23BCS00001', name: 'Sample User'),
      attendance: attendance,
      marks: marks,
      results: results,
      notices: notices,
      feeSummary: feeSummary,
    );

void main() {
  test('First-sync guard emits zero alerts and seeds baseline silently', () {
    final snap = _snap(
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CSH-101',
          subjectName: 'Algorithms',
          delivered: 10,
          attended: 6, // 60% < 75%
        ),
      ],
      notices: const [
        NoticeItem(
          id: 'n1',
          category: 'General',
          title: 'Old notice',
          body: '',
          date: '2026-12-28',
        ),
      ],
      feeSummary: const FeeSummary(
        totalDemand: 50000,
        totalPaid: 45000,
        balanceDue: 5000,
        receipts: [],
      ),
    );

    final res = SmartAlertEngine.evaluate(
      previous: null,
      next: snap,
      prefs: const AppPreferences(),
    );
    expect(res.alerts, isEmpty);
    expect(res.updatedPrefs.hasEstablishedAlertBaseline, isTrue);
    expect(res.updatedPrefs.alertedLowAttendanceSubjects, contains('23CSH-101'));
    expect(res.updatedPrefs.alertedNoticeIds, contains('n1'));
    expect(res.updatedPrefs.lastAlertedBalanceDue, 5000);
  });

  test('Marks & Result diff alerts fire cleanly and respect Privacy Masking', () {
    final prev = _snap(
      marks: const [
        SubjectMarks(
          subjectCode: '23CSH-101',
          subjectName: 'COA',
          components: [MarkComponent(title: 'MST-1', maxMarks: 20, obtained: 16)],
        ),
      ],
      results: const [
        SemesterResult(
          semester: 'Sem 1',
          session: '2025-26',
          sgpa: 8.1,
          cgpa: 8.1,
          subjects: [],
        ),
      ],
    );
    final next = _snap(
      marks: const [
        SubjectMarks(
          subjectCode: '23CSH-101',
          subjectName: 'COA',
          components: [
            MarkComponent(title: 'MST-1', maxMarks: 20, obtained: 16),
            MarkComponent(title: 'MST-2', maxMarks: 20, obtained: 18),
          ],
        ),
      ],
      results: const [
        SemesterResult(
          semester: 'Sem 1',
          session: '2025-26',
          sgpa: 8.1,
          cgpa: 8.1,
          subjects: [],
        ),
        SemesterResult(
          semester: 'Sem 2',
          session: '2025-26',
          sgpa: 8.42,
          cgpa: 8.26,
          subjects: [],
        ),
      ],
    );
    final basePrefs = const AppPreferences(hasEstablishedAlertBaseline: true);

    final normal = SmartAlertEngine.evaluate(
      previous: prev,
      next: next,
      prefs: basePrefs,
    );
    expect(normal.alerts, hasLength(2));
    expect(normal.alerts[0].title, 'New marks: COA');
    expect(normal.alerts[0].body, 'MST-2 (18/20)');
    expect(normal.alerts[0].payload, 'route:academics_marks');
    expect(normal.alerts[1].title, 'Result declared: Sem 2');
    expect(normal.alerts[1].body, 'SGPA 8.42');
    expect(normal.alerts[1].payload, 'route:academics_results');

    final masked = SmartAlertEngine.evaluate(
      previous: prev,
      next: next,
      prefs: basePrefs.copyWith(hideCgpa: true),
    );
    expect(masked.alerts[0].body, 'New marks published in Unify');
    expect(masked.alerts[0].body, isNot(contains('18')));
    expect(masked.alerts[1].title, 'New semester result available');
    expect(masked.alerts[1].body, isNot(contains('8.42')));
  });

  test('Attendance warning fires once per crossing and resets only on recovery', () {
    final safeSnap = _snap(
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CSH-201',
          subjectName: 'OS',
          delivered: 10,
          attended: 9, // 90% safe (2 bunks left at 75%)
        ),
      ],
    );
    final lowSnap = _snap(
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CSH-201',
          subjectName: 'OS',
          delivered: 10,
          attended: 7, // 70% < 75%
        ),
      ],
    );
    final recoveredSnap = _snap(
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CSH-201',
          subjectName: 'OS',
          delivered: 16,
          attended: 14, // 87.5% safe
        ),
      ],
    );

    final start = const AppPreferences(hasEstablishedAlertBaseline: true);
    final drop1 = SmartAlertEngine.evaluate(
      previous: safeSnap,
      next: lowSnap,
      prefs: start,
    );
    expect(drop1.alerts, hasLength(1));
    expect(drop1.alerts.first.payload, 'route:attendance');

    // Repeated sync while still short does NOT re-alert
    final repeat = SmartAlertEngine.evaluate(
      previous: lowSnap,
      next: lowSnap,
      prefs: drop1.updatedPrefs,
    );
    expect(repeat.alerts, isEmpty);

    // Recovery clears crossing flag
    final recovered = SmartAlertEngine.evaluate(
      previous: lowSnap,
      next: recoveredSnap,
      prefs: repeat.updatedPrefs,
    );
    expect(recovered.updatedPrefs.alertedLowAttendanceSubjects, isEmpty);

    // Crossing below goal again alerts anew
    final drop2 = SmartAlertEngine.evaluate(
      previous: recoveredSnap,
      next: lowSnap,
      prefs: recovered.updatedPrefs,
    );
    expect(drop2.alerts, hasLength(1));
  });

  test('Notices and Pending Dues deduplicate properly', () {
    final prev = _snap(
      notices: const [
        NoticeItem(
          id: 'n1',
          category: 'General',
          title: 'Old',
          body: '',
          date: '2026-12-28',
        ),
      ],
      feeSummary: const FeeSummary(
        totalDemand: 50000,
        totalPaid: 50000,
        balanceDue: 0,
        receipts: [],
      ),
    );
    final next = _snap(
      notices: const [
        NoticeItem(
          id: 'n1',
          category: 'General',
          title: 'Old',
          body: '',
          date: '2026-12-28',
        ),
        NoticeItem(
          id: 'n2',
          category: 'Important',
          title: 'New Notice',
          body: '',
          date: '2026-12-29',
        ),
      ],
      feeSummary: const FeeSummary(
        totalDemand: 55000,
        totalPaid: 50000,
        balanceDue: 5000,
        receipts: [],
      ),
    );
    final base = const AppPreferences(
      hasEstablishedAlertBaseline: true,
      alertedNoticeIds: {'n1'},
    );

    final first = SmartAlertEngine.evaluate(
      previous: prev,
      next: next,
      prefs: base,
    );
    expect(first.alerts, hasLength(2));
    expect(first.alerts[0].payload, 'route:notices');
    expect(first.alerts[1].payload, 'route:fees');

    // Syncing same notice & due balance produces 0 alerts
    final second = SmartAlertEngine.evaluate(
      previous: next,
      next: next,
      prefs: first.updatedPrefs,
    );
    expect(second.alerts, isEmpty);
  });

  test('Exam reminder scheduling computes 20:00 eve and 60m prior, skips past, and maps deep links', () {
    final now = DateTime(2027, 1, 10, 9, 0);
    const exams = [
      ExamScheduleEntry(
        subjectCode: '23CSH-100',
        subjectName: 'Past Paper',
        date: '05 Jan 2027',
        timeSlot: '13:30',
        room: 'B1',
        seatNo: '10',
      ),
      ExamScheduleEntry(
        subjectCode: '23CSH-312',
        subjectName: 'Operating Systems',
        date: '15 Jan 2027',
        timeSlot: '13:30',
        room: 'B4',
        seatNo: '30',
      ),
    ];

    final specs = NotificationService.computeExamReminderSpecs(
      dateSheet: exams,
      importantMessages: const [],
      now: now,
    );
    expect(specs, hasLength(2));
    expect(specs[0].title, 'Exam tomorrow · 1:30 PM');
    expect(specs[0].scheduledAt, DateTime(2027, 1, 14, 20, 0));
    expect(specs[0].payload, 'route:datesheet');
    expect(specs[1].title, 'Exam in 1 hour');
    expect(specs[1].scheduledAt, DateTime(2027, 1, 15, 12, 30));
    expect(specs[0].id, inInclusiveRange(50000, 99999));
    expect(specs[1].id, inInclusiveRange(50000, 99999));
    expect(specs[0].id, isNot(specs[1].id));

    // Deterministic IDs across calls
    final specs2 = NotificationService.computeExamReminderSpecs(
      dateSheet: exams,
      importantMessages: const [],
      now: now,
    );
    expect(specs2[0].id, specs[0].id);
    expect(specs2[1].id, specs[1].id);

    // Payload -> route mapping
    expect(
      NotificationService.resolveRouteFromPayload('route:academics_marks'),
      '/academics?tab=marks',
    );
    expect(
      NotificationService.resolveRouteFromPayload('route:academics_results'),
      '/academics?tab=results',
    );
    expect(
      NotificationService.resolveRouteFromPayload('route:attendance'),
      '/attendance',
    );
    expect(
      NotificationService.resolveRouteFromPayload('route:datesheet'),
      '/datesheet',
    );
    expect(
      NotificationService.resolveRouteFromPayload('route:notices'),
      '/notices',
    );
    expect(
      NotificationService.resolveRouteFromPayload('route:fees'),
      '/fees',
    );
    expect(
      NotificationService.resolveRouteFromPayload('route:timetable'),
      '/timetable',
    );
  });

  testWidgets('Settings displays all granular Notification toggles', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _NotifSettingsController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: _snap(),
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: CuTheme.dark(), home: const SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Notices & Fee Alerts'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('NOTIFICATIONS'), findsOneWidget);
    expect(find.text('Exam Reminders'), findsOneWidget);
    expect(find.text('Marks & Result Alerts'), findsOneWidget);
    expect(find.text('Attendance Warnings'), findsOneWidget);
    expect(find.text('Notices & Fee Alerts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
