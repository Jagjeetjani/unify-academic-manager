import 'dart:convert';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/core/widgets/cached_student_avatar.dart';
import 'package:cu_pulse/core/widgets/unify_logo.dart';
import 'package:cu_pulse/features/academics/widgets/polar_petal_chart.dart';
import 'package:cu_pulse/features/attendance/attendance_page.dart';
import 'package:cu_pulse/features/attendance/widgets/goal_tick_progress_bar.dart';
import 'package:cu_pulse/features/campus/campus_shared.dart';
import 'package:cu_pulse/features/campus/datesheet_page.dart';
import 'package:cu_pulse/features/campus/fees_page.dart';
import 'package:cu_pulse/features/campus/more_hub_page.dart';
import 'package:cu_pulse/features/campus/notices_page.dart';
import 'package:cu_pulse/features/campus/profile_id_card_page.dart';
import 'package:cu_pulse/features/mess/mess_menu_models.dart';
import 'package:cu_pulse/features/mess/mess_pass_helpers.dart';
import 'package:cu_pulse/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

class _PolishController extends AppController {
  _PolishController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  Future<void> ensureSectionLoaded(String section) async {}

  @override
  Future<void> updatePreferences(AppPreferences prefs) async {
    state = state.copyWith(preferences: prefs);
  }
}

void main() {
  // 1x1 valid PNG pixel for base64 avatar memoization tests (zero PII).
  final samplePngBase64 = base64Encode(const <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]);

  testWidgets('UnifyColdBootLogoMark cross-fades ribbons into seamless PNG and honors disableAnimations', (tester) async {
    // Mid-crossfade shows both ribbon and PNG layers.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: UnifyColdBootLogoMark(
              size: 88,
              ribbonProgress: 1.0,
              crossFadeProgress: 0.5,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('boot-ribbon-layer')), findsOneWidget);
    expect(find.byKey(const ValueKey('boot-png-layer')), findsOneWidget);

    // Completed crossfade renders only the seamless PNG tile.
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: UnifyColdBootLogoMark(
              size: 88,
              ribbonProgress: 1.0,
              crossFadeProgress: 1.0,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('boot-ribbon-layer')), findsNothing);
    expect(find.byType(Image), findsOneWidget);

    // Reduced-motion skips directly to static PNG regardless of progress.
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: Center(
              child: UnifyColdBootLogoMark(
                size: 88,
                ribbonProgress: 0.2,
                crossFadeProgress: 0.0,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('boot-ribbon-layer')), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('CachedStudentAvatar memoizes decoded MemoryImage instances', () {
    CachedStudentAvatar.clearCache();
    final a = CachedStudentAvatar.imageProviderForBase64(samplePngBase64);
    final b = CachedStudentAvatar.imageProviderForBase64(samplePngBase64);
    expect(a, isNotNull);
    expect(identical(a, b), isTrue);
    expect(CachedStudentAvatar.cacheEntryCount, 1);
    expect(CachedStudentAvatar.imageProviderForBase64(''), isNull);
  });

  test('Formatting helpers clean labels, dates, notices, and week strings', () {
    expect(cleanProgramLabel('CS201::B.E. (CSE)'), 'B.E. (CSE)');
    expect(cleanProgramLabel('B.E. (CSE)'), 'B.E. (CSE)');

    expect(formatFriendlyWeekOf('2026-12-28'), 'Week of 28 Dec');
    expect(formatFriendlyWeekOf('2027-01-04'), 'Week of 4 Jan');

    expect(formatPetalLabel('Object Oriented Programming - I'), 'OOP');
    expect(
      formatPetalLabel('Computer Organization and Architecture'),
      'Comp. Org.',
    );
    expect(formatPetalLabel('Signals & Systems - II'), 'Signals & Sys.');

    final now = DateTime(2026, 12, 29, 15, 0);
    expect(formatFriendlyNoticeDate('2026-12-29', now: now), 'Today');
    expect(formatFriendlyNoticeDate('2026-12-28T09:00:00', now: now), 'Yesterday');
    expect(formatFriendlyNoticeDate('2026-12-25', now: now), '25 Dec');

    expect(formatNoticeAlertBody('1 component(s) available.'), '1 assessment available');
    expect(formatNoticeAlertBody('4 component(s) available.'), '4 assessments available');

    final afterDinner = resolveActiveMealWindow(
      DateTime(2026, 12, 29, 22, 30),
      use24Hour: false,
    );
    expect(afterDinner.isTomorrow, isTrue);
    expect(afterDinner.nextMealLabel, 'Breakfast');
  });

  testWidgets('FeesPage hides summary totals, filters failed attempts, shows Pending Dues only when > 0, and syncs More badge', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final feeSummary = const FeeSummary(
      totalDemand: 100000,
      totalPaid: 95000,
      balanceDue: 5000,
      dueDate: '2 paid • 1 failed online',
      receipts: [
        FeeReceipt(
          receiptNo: 'R-1001',
          date: '10 Aug 2026',
          amount: 0,
          head: 'Official Receipt (2026-2027)',
          status: 'Paid',
        ),
        FeeReceipt(
          receiptNo: 'TXN-FAIL',
          date: '11 Aug 2026',
          amount: 5000,
          head: 'Online Payment',
          status: 'Failed',
        ),
        FeeReceipt(
          receiptNo: 'TXN-OK',
          date: '12 Aug 2026',
          amount: 95000,
          head: 'Online Payment',
          status: 'Paid',
        ),
      ],
    );
    expect(filterDownloadableReceipts(feeSummary), hasLength(2));

    final snap = AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 29, 10, 0),
      profile: const StudentProfile(uid: '23BCS00001', name: 'Test User', program: 'CS201::B.E. (CSE)'),
      feeSummary: feeSummary,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _PolishController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: CuTheme.dark(), home: const FeesPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Total Demand'), findsNothing);
    expect(find.text('2 paid • 1 failed online'), findsNothing);
    expect(find.text('Pending Dues'), findsOneWidget);
    expect(find.text('RECEIPTS'), findsOneWidget);
    expect(find.text('TXN-FAIL'), findsNothing);
    expect(find.text('Official'), findsNothing);
    expect(find.text('PDF'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // Zero dues hides Pending Dues banner completely.
    final zeroSnap = snap.copyWith(
      feeSummary: const FeeSummary(
        totalDemand: 95000,
        totalPaid: 95000,
        balanceDue: 0,
        receipts: [
          FeeReceipt(
            receiptNo: 'R-2001',
            date: '10 Aug 2026',
            amount: 0,
            head: 'Official Receipt (2026-2027)',
            status: 'Paid',
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('zero-dues'),
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _PolishController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: zeroSnap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: CuTheme.dark(), home: const FeesPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pending Dues'), findsNothing);

    // More hub badge matches filtered receipt count (2, excluding failed attempt).
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('more-badge'),
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _PolishController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: CuTheme.dark(), home: const MoreHubPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Campus'), findsNothing);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Hostel & Mess'), findsNothing);
    expect(find.text('B.E. (CSE)'), findsNothing); // inside combined uid · program string
    expect(find.textContaining('CS201::'), findsNothing);
    expect(find.textContaining('23BCS00001 · B.E. (CSE)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AttendancePage 0/0 renders intentional empty state with goal-tick track', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final snap = AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 29, 10, 0),
      profile: const StudentProfile(uid: '23BCS00001', name: 'Test User'),
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CSH-101',
          subjectName: 'Algorithms',
          delivered: 0,
          attended: 0,
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _PolishController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: CuTheme.dark(), home: const AttendancePage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No classes yet'), findsOneWidget);
    expect(find.text('0 / 0 classes'), findsOneWidget);
    expect(find.byType(CuGoalTickProgressBar), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings polish removes OCR subtitle, renames Sync Status, and uses chevron Auto-sync sheet', (tester) async {
    final snap = AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 29, 10, 0),
      profile: const StudentProfile(uid: '23BCS00001', name: 'Test User'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _PolishController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  backgroundSyncHours: 6,
                ),
              ),
            ),
          ),
        ],
        child: MaterialApp(theme: CuTheme.dark(), home: const SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Offline OCR during login'), findsNothing);
    expect(find.text('CUIMS Sync Status'), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-auto-sync-row')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sync Status'), findsOneWidget);
    expect(find.byType(DropdownButton<int>), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings-auto-sync-row')));
    await tester.pumpAndSettle();
    expect(find.text('Every 12 hours'), findsOneWidget);
    await tester.tap(find.text('Every 12 hours'));
    await tester.pumpAndSettle();
    expect(find.text('12h'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DateSheet inline mode, Notices formatting, and Digital ID 360dp @ 1.3x safety', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final snap = AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 29, 10, 0),
      profile: const StudentProfile(
        uid: '23BCS00001',
        name: 'Sample Student',
        program: 'CS201::B.E. (CSE)',
        section: '23BCS_KRG-3B',
        semester: '6',
        batch: '2023',
        email: 'student.name.very.long@cumail.example.edu',
      ),
      dateSheet: const [
        ExamScheduleEntry(
          subjectCode: '23CSH-312',
          subjectName: 'Operating Systems',
          date: '10 Dec 2026',
          timeSlot: '13:30',
          room: 'B4',
          seatNo: '30',
          category: 'Final',
        ),
      ],
      notices: const [
        NoticeItem(
          id: 'n1',
          category: 'Important',
          title: 'Circular',
          body: 'Sample notice body',
          date: '2026-12-25',
        ),
      ],
    );

    final state = AppState(
      isInitialized: true,
      bundle: PortalBundle.cuimsDefault(),
      snapshot: snap,
      preferences: const AppPreferences(portalId: 'cuims_mohali'),
      alerts: [
        ChangeAlert(
          id: 'a1',
          category: 'Marks',
          title: 'New marks published: OS',
          body: '3 component(s) available.',
          createdAtIso: DateTime.now().toIso8601String(),
        ),
      ],
    );

    // DateSheet mode inline
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('ds-1.3'),
        overrides: [appControllerProvider.overrideWith((_) => _PolishController(state))],
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MaterialApp(theme: CuTheme.dark(), home: const DateSheetPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('23CSH-312 · Offline'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Notices friendly date + normalized assessment text
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('nt-1.3'),
        overrides: [appControllerProvider.overrideWith((_) => _PolishController(state))],
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MaterialApp(theme: CuTheme.dark(), home: const NoticesPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('25 Dec'), findsOneWidget);
    expect(find.text('3 assessments available'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Digital ID @ 360dp & 1.3x
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('id-1.3'),
        overrides: [appControllerProvider.overrideWith((_) => _PolishController(state))],
        child: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MaterialApp(theme: CuTheme.dark(), home: const ProfileIdCardPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('23BCS_KRG-3B'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
