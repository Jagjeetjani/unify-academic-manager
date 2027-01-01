import 'dart:async';
import 'dart:typed_data';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/secure_credentials.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/core/widgets/code128_barcode.dart';
import 'package:cu_pulse/core/widgets/shared_widgets.dart';
import 'package:cu_pulse/core/widgets/unify_logo.dart';
import 'package:cu_pulse/features/academics/widgets/internal_standing_card.dart';
import 'package:cu_pulse/features/academics/widgets/polar_petal_chart.dart';
import 'package:cu_pulse/features/attendance/subject_detail_page.dart';
import 'package:cu_pulse/features/attendance/widgets/horizon_ruler_scrubber.dart';
import 'package:cu_pulse/features/attendance/widgets/subject_course_plan_tab.dart';
import 'package:cu_pulse/features/campus/datesheet_page.dart';
import 'package:cu_pulse/features/campus/mess_barcode_page.dart';
import 'package:cu_pulse/features/campus/profile_id_card_page.dart';
import 'package:cu_pulse/features/duo/duo_page.dart';
import 'package:cu_pulse/features/mess/blurred_shimmer_qr.dart';
import 'package:cu_pulse/features/mess/mess_menu_models.dart';
import 'package:cu_pulse/features/mess/mess_pass_sheet.dart';
import 'package:cu_pulse/features/mess/weekly_mess_menu_sheet.dart';
import 'package:cu_pulse/features/onboarding/first_login_sync_view.dart';
import 'package:cu_pulse/features/settings/settings_page.dart';
import 'package:cu_pulse/features/shell/main_shell.dart';
import 'package:cu_pulse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'support/fake_portal_adapter.dart';

class _TestCredentialsStore extends SecureCredentialsStore {
  @override
  Future<String?> readSessionCookies() async => null;

  @override
  Future<void> saveSessionCookies(String cookiesJson) async {}

  @override
  Future<void> clearSessionCookies() async {}

  @override
  Future<(String uid, String password)?> readCuimsCredentials() async => null;

  @override
  Future<void> clearCuimsCredentials() async {}
}

class _TestAppController extends AppController {
  _TestAppController(AppState initial)
      : super(
          database: AcademicDatabase.openInMemory(
            FieldCipher(FieldCipher.generateRandomKey()),
          ),
          credentialsStore: _TestCredentialsStore(),
          registry: PortalRegistry()
            ..register('cuims_mohali', (b) => FakePortalAdapter(bundle: b)),
        ) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  Future<void> loadSubjectLectures(String subjectCode) async {}

  @override
  Future<Uint8List?> fetchLecturePlanPdf(
    String courseCode,
    String coursePlanUrl,
  ) async =>
      null;

  @override
  Future<void> refreshSnapshot({
    bool bypassCooldown = false,
    bool silent = false,
    double progressBase = 0.05,
    double progressSpan = 0.90,
  }) async {
    state = state.copyWith(clearError: true);
  }

  @override
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode() async => PortalOk(
        MessBarcodeToken(
          code: 'DEMO-MEAL-2601',
          validSeconds: 12,
          sessionExpired: false,
          fetchedAtUtc: DateTime.utc(2026, 12, 28, 12, 0),
          imageBytes: Uint8List(0),
        ),
      );
}

class _BootTestAppController extends _TestAppController {
  _BootTestAppController(super.initial, this._targetState);
  final AppState _targetState;
  int postBootCalls = 0;

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {
    state = _targetState;
    if (!deferPostBootTasks) {
      runPostBootTasks();
    }
  }

  @override
  void runPostBootTasks() {
    postBootCalls++;
  }
}

class _ControllableMessController extends _TestAppController {
  _ControllableMessController(super.initial, this._onFetch);
  final Future<PortalResult<MessBarcodeToken>> Function() _onFetch;
  int fetchCount = 0;

  @override
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode() {
    fetchCount++;
    return _onFetch();
  }
}

void main() {
  testWidgets('UnifyLogoMark renders seamless AppIcon asset across animation phases', (tester) async {
    for (final p in [0.0, 0.5, 1.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: UnifyLogoMark(size: 88, progress: p),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(UnifyLogoMark), findsOneWidget);
      final img = tester.widget<Image>(
        find.descendant(
          of: find.byType(UnifyLogoMark),
          matching: find.byType(Image),
        ),
      );
      expect(img.image, const AssetImage(UnifyLogoMark.assetPath));
      expect(img.gaplessPlayback, isTrue);
      expect(
        find.descendant(
          of: find.byType(UnifyLogoMark),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Unauthenticated launch renders minimal Unify LoginPage at 360dp & 393dp (Light & Dark)', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in const [Size(360, 800), Size(393, 852)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      for (final choice in [AppThemeChoice.light, AppThemeChoice.dark]) {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey('login_${size.width.toInt()}_${choice.name}'),
            overrides: [
              appControllerProvider.overrideWith(
                (_) => _TestAppController(
                  AppState(
                    isInitialized: true,
                    bundle: PortalBundle.cuimsDefault(),
                    preferences: AppPreferences(themeChoice: choice),
                  ),
                ),
              ),
            ],
            child: const CuPulseApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(UnifyLogoMark), findsOneWidget);
        expect(find.text('Unify'), findsOneWidget);
        expect(find.text('Unified Campus Hub'), findsOneWidget);
        expect(find.text('University ID'), findsOneWidget);
        expect(find.text('Password'), findsOneWidget);
        expect(find.text('Sign In'), findsOneWidget);
        expect(find.text('Demo Mode'), findsNothing);
        expect(find.text('Restore .cuabak'), findsOneWidget);
        // Debug diagnostics must NOT clutter the main login form
        expect(find.text('Capture Debug Diagnostics'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    }

    // Opening debug icon sheet reveals diagnostics toggle cleanly
    await tester.tap(find.byTooltip('Developer diagnostics'));
    await tester.pumpAndSettle();
    expect(find.text('Capture Debug Diagnostics'), findsOneWidget);
  });

  testWidgets('Authenticated demo session renders adaptive Home tab', (tester) async {
    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsWidgets);
    for (final label in [
      'Digital ID',
      'Datesheet',
      'Notices',
      'Leaves',
      'Marks',
      'Results',
      'Fees',
      'Duo Mode',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('SUBJECT RISK WATCH'), findsOneWidget);
    expect(find.text('WHAT CHANGED'), findsOneWidget);
    expect(find.text('81.1%'), findsNothing);
    expect(find.text('CGPA'), findsNothing);
    expect(find.bySemanticsLabel('Attendance'), findsOneWidget);
    expect(find.bySemanticsLabel('Timetable'), findsOneWidget);
    expect(find.bySemanticsLabel('Academics'), findsOneWidget);
    expect(find.bySemanticsLabel('More'), findsOneWidget);

    // Tapping Row-2 tile "Results" opens Academics directly on Results & GPA
    await tester.tap(find.text('Results'));
    await tester.pumpAndSettle();
    expect(find.text('Results & GPA'), findsOneWidget);
    expect(find.text('SEMESTER 5'), findsOneWidget);
  });

  testWidgets('Academics Marks tab renders PolarPetalChart, View pill and inset accordions', (tester) async {
    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Academics tab (icon-only inactive dock button via Semantics)
    await tester.tap(find.bySemanticsLabel('Academics'));
    await tester.pumpAndSettle();

    expect(find.text('INTERNAL STANDING'), findsOneWidget);
    expect(find.byType(PolarPetalChart), findsOneWidget);
    expect(find.text('Sem 6'), findsOneWidget);
    expect(find.text('4 Subjects · 12 Assessments'), findsOneWidget);
    expect(find.text('80% Target'), findsOneWidget);
    // Readable subject names inside InternalStandingCard, never raw course codes
    expect(
      find.descendant(
        of: find.byType(InternalStandingCard),
        matching: find.textContaining('Design & Analysis of Algorithms'),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: find.byType(InternalStandingCard),
        matching: find.textContaining('23CSH-312'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(InternalStandingCard),
        matching: find.textContaining('23CST-318'),
      ),
      findsNothing,
    );
    // All subjects start collapsed by default
    expect(find.text('MST 1'), findsNothing);

    // Scroll so floating View pill clears the dock overlay, then tap View
    await tester.drag(find.byType(ListView).first, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.text('View'), findsOneWidget);
    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();

    // Tapping View expands the top subject (Design & Analysis of Algorithms) + EST helper
    expect(find.text('MST 1'), findsOneWidget);
    expect(find.text('Assignment 1'), findsOneWidget);
    expect(find.textContaining('EST est. /58:'), findsOneWidget);
  });

  testWidgets('Academics Results tab renders Credit-Share Ledger, Pass fix & GPA studio', (tester) async {
    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final baseSnap = demoRes!.dataOrNull!;
    // Clone latest semester with an extra QUALIFIED non-GPA subject to verify Pass fix
    final updatedResults = [...baseSnap.results];
    final lastSem = updatedResults.last;
    updatedResults[updatedResults.length - 1] = SemesterResult(
      semester: lastSem.semester,
      session: lastSem.session,
      sgpa: lastSem.sgpa,
      cgpa: lastSem.cgpa,
      subjects: [
        ...lastSem.subjects,
        const SubjectGrade(
          subjectCode: '23HST-309',
          subjectName: 'Professional Ethics',
          credits: 2,
          grade: 'C+',
        ),
        const SubjectGrade(
          subjectCode: '23GP-301',
          subjectName: 'Community Service',
          credits: 1,
          grade: 'QUALIFIED',
        ),
      ],
    );
    final snap = baseSnap.copyWith(results: updatedResults);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Academics -> Results & GPA
    await tester.tap(find.bySemanticsLabel('Academics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Results & GPA'));
    await tester.pumpAndSettle();

    expect(find.text('CGPA'), findsWidgets);
    expect(find.text('8.64'), findsOneWidget);
    final sem1Pill = find.descendant(
      of: find.byType(SingleChildScrollView),
      matching: find.text('Sem 1'),
    );
    final sem5Pill = find.descendant(
      of: find.byType(SingleChildScrollView),
      matching: find.text('Sem 5'),
    );
    expect(sem1Pill, findsOneWidget);
    expect(sem5Pill, findsOneWidget);
    expect(find.text('SEMESTER 5'), findsOneWidget);
    expect(find.text('SGPA 9.05'), findsOneWidget);
    expect(find.text('Sort: Impact ↓'), findsOneWidget);
    expect(find.text('O'), findsOneWidget);
    expect(find.text('A+'), findsWidgets);
    expect(find.text('C+'), findsOneWidget);
    expect(find.textContaining('· 10.0'), findsNothing);
    expect(find.textContaining('· 9.0'), findsNothing);
    // Verify C+ uses Apple System Orange tint instead of neutral gray
    final cPlusText = tester.widget<Text>(find.text('C+'));
    expect(cPlusText.style?.color, CuPalette.warning);
    // Qualifying course renders sleek "Pass" pill and never "0 pts" or "QUALIFIED"
    expect(find.text('Pass'), findsOneWidget);
    expect(find.text('0 pts'), findsNothing);
    expect(find.textContaining('QUAL'), findsNothing);

    // Scroll slightly so Sort pill clears the floating dock overlay, then toggle sort
    await tester.drag(find.byType(ListView).first, const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort: Impact ↓'));
    await tester.pumpAndSettle();
    expect(find.text('Sort: Grade ↓'), findsOneWidget);

    // Switch semester via pill chip
    await tester.tap(sem1Pill);
    await tester.pumpAndSettle();
    expect(find.text('SEMESTER 1'), findsOneWidget);
    expect(find.text('SGPA 8.12'), findsOneWidget);
    expect(find.text('Programming in C'), findsOneWidget);

    // Scroll to What-If & Target CGPA Studio and expand it
    await tester.drag(find.byType(ListView).first, const Offset(0, -640));
    await tester.pumpAndSettle();
    expect(find.text('Simulate Grades'), findsNothing);

    await tester.tap(find.text('What-If & Target CGPA Studio'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(find.text('Simulate Grades'), findsOneWidget);
    expect(find.text('Target CGPA'), findsOneWidget);

    // Switch to Target CGPA mode and verify required SGPA callout renders
    await tester.tap(find.text('Target CGPA'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SGPA this semester'), findsOneWidget);
  });

  testWidgets('Timetable fits Mon-Sat at 360dp, uses 12h format, cleans rooms & saves note', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final baseSnap = demoRes!.dataOrNull!;
    final snap = baseSnap.copyWith(
      timetable: [
        const TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '13:40',
          endTime: '14:30',
          subjectCode: '23CST-901',
          subjectName: 'Software Testing',
          room: 'Room Block-C1-208-A',
          teacherName: 'Faculty Sample',
          group: 'B',
          sessionType: 'L',
        ),
        const TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '14:30',
          endTime: '15:20',
          subjectCode: '23CSP-902',
          subjectName: 'Testing Lab',
          room: 'Room Block-C3-101',
          teacherName: 'Faculty Sample',
          group: 'G1',
          sessionType: 'P',
        ),
        const TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '15:20',
          endTime: '16:10',
          subjectCode: '23CSP-902',
          subjectName: 'Testing Lab',
          room: 'Room Block-C3-101',
          teacherName: 'Faculty Sample',
          group: 'G1',
          sessionType: 'P',
        ),
        ...baseSnap.timetable.where((s) => s.dayOfWeek != 'Mon'),
      ],
      attendance: [
        const SubjectAttendance(
          subjectCode: '23CST-901',
          subjectName: 'Software Testing',
          delivered: 20,
          attended: 17,
          type: 'L',
        ),
        ...baseSnap.attendance,
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Timetable'));
    await tester.pumpAndSettle();

    // All 6 days visible cleanly at 360dp
    for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']) {
      expect(find.text(d), findsOneWidget);
    }

    await tester.tap(find.text('Mon'));
    await tester.pumpAndSettle();

    // Raw period count (3), 12h default format, cleaned room, SEPARATE cards (no merging) & move divider
    expect(find.textContaining('MON · 3 CLASSES'), findsOneWidget);
    expect(find.text('1:40'), findsOneWidget);
    expect(find.text('PM'), findsWidgets);
    expect(find.textContaining('Room Block-'), findsNothing);
    expect(find.textContaining('C1-208-A'), findsOneWidget);
    expect(find.text('2 slots'), findsNothing);
    expect(find.text('Testing Lab'), findsNWidgets(2));
    expect(find.text('Move: C1 → C3'), findsOneWidget);
    expect(find.text('85%'), findsWidgets);

    // Tap class card to open ClassDetailSheet with Bunk Impact + save Quick Note
    await tester.tap(find.text('Software Testing'));
    await tester.pumpAndSettle();
    expect(find.text('BUNK IMPACT'), findsOneWidget);
    expect(find.text('Skip this class'), findsOneWidget);

    await tester.tap(find.text('Bring lab file'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save Note'));
    await tester.tap(find.text('Save Note'));
    await tester.pumpAndSettle();

    expect(find.text('Bring lab file'), findsOneWidget);
  });

  testWidgets('SettingsPage shows 24-Hour Time switch defaulting to off', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('AMOLED'), findsOneWidget);
    expect(find.text('24-Hour Time'), findsOneWidget);
    final tileFinder = find.ancestor(
      of: find.text('24-Hour Time'),
      matching: find.byType(SwitchListTile),
    );
    final tile = tester.widget<SwitchListTile>(tileFinder);
    expect(tile.value, isFalse);

    expect(find.text('ACADEMICS & PRIVACY'), findsOneWidget);
    expect(find.text('Global Attendance Goal'), findsOneWidget);
    expect(find.text('Privacy Masking'), findsOneWidget);
    expect(find.text('Mess QR Max Brightness'), findsOneWidget);
    final brightTile = tester.widget<SwitchListTile>(
      find.ancestor(
        of: find.text('Mess QR Max Brightness'),
        matching: find.byType(SwitchListTile),
      ),
    );
    expect(brightTile.value, isTrue);

    await tester.scrollUntilVisible(
      find.text('Reset Local Data'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('SYNC & DIAGNOSTICS'), findsOneWidget);
    expect(find.text('BACKUP & DATA'), findsOneWidget);
    expect(find.text('Encrypted Backup (.cuabak)'), findsOneWidget);
    expect(find.text('Reset Local Data'), findsOneWidget);
  });

  testWidgets('Home at 360dp omits CGPA and overall %, renders risk watch & changes', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsWidgets);
    for (final label in [
      'Digital ID',
      'Datesheet',
      'Notices',
      'Leaves',
      'Marks',
      'Results',
      'Fees',
      'Duo Mode',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Settings'), findsNothing);
    expect(find.text('SUBJECT RISK WATCH'), findsOneWidget);
    expect(find.text('WHAT CHANGED'), findsOneWidget);
    expect(find.text('Mess QR'), findsNothing);
    expect(find.text('81.1%'), findsNothing);
    expect(find.byType(CuGoalTickProgressBar), findsNothing);
    expect(find.text('CGPA'), findsNothing);
    expect(find.textContaining('SGPA'), findsNothing);

    // Tapping Row-2 tile "Duo Mode" navigates cleanly to DuoPage
    await tester.tap(find.text('Duo Mode'));
    await tester.pumpAndSettle();
    expect(find.byType(DuoPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Academics Results & GPA renders cleanly at 360dp with zero overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Results'));
    await tester.pumpAndSettle();
    expect(find.text('Results & GPA'), findsOneWidget);
    expect(find.text('SGPA'), findsOneWidget);
    expect(find.text('CGPA'), findsWidgets);
    expect(find.text('SEMESTER 5'), findsOneWidget);
  });

  testWidgets('SubjectCoursePlanTab renders live-fetched PDF and fallback Retry cleanly', (tester) async {
    final validPdf = Uint8List.fromList([
      ...('%PDF-1.4\n'.codeUnits),
      ...List<int>.filled(120, 0x20),
    ]);
    const subject = SubjectAttendance(
      subjectCode: '23CSH-312',
      subjectName: 'Operating Systems',
      delivered: 20,
      attended: 17,
    );
    const course = CourseInfo(
      courseCode: '23CSH-312',
      courseName: 'Operating Systems',
      credits: 4,
      coursePlanUrl:
          'cuims://lecture-plan?eventTarget=ctl00%24ContentPlaceHolder1%24gvMyCourses%24ctl02%24btnDownloadLP&code=23CSH-312',
    );

    // Case 1: Fetch succeeds with valid PDF bytes -> ready banner enabled
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SubjectCoursePlanTab(
              subject: subject,
              course: course,
              goalPercent: 75,
              isCustomGoal: false,
              isMuted: false,
              onPickGoal: () {},
              onToggleMute: (_) {},
              onFetchPdf: (_, __) async => validPdf,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lecture plan PDF ready'), findsOneWidget);
    expect(find.text('Zoom, search, and share PDF'), findsOneWidget);

    // Case 2: Fetch returns null -> graceful fallback + Retry button
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SubjectCoursePlanTab(
              key: const ValueKey('fallback_tab'),
              subject: subject,
              course: course,
              goalPercent: 75,
              isCustomGoal: false,
              isMuted: false,
              onPickGoal: () {},
              onToggleMute: (_) {},
              onFetchPdf: (_, __) async {
                calls++;
                return null;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load lecture plan PDF"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('Campus (More) tab renders non-overlapping ID Pass and Mess QR Pass cards at 360dp', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('More'));
    await tester.pumpAndSettle();

    expect(find.text('Campus'), findsNothing);
    expect(find.text('More'), findsNWidgets(2)); // header + dock pill
    expect(find.text('Hostel & Mess'), findsNothing);
    expect(find.text('Weekly Mess Menu'), findsOneWidget);
    expect(find.text('ID Pass'), findsOneWidget);
    expect(find.text('Mess QR Pass'), findsOneWidget);
    expect(find.text('Show QR'), findsOneWidget);
    expect(find.text('Mess Meal Barcode'), findsNothing);
    // Confirm vertical separation (zero overlap between ID Pass card bottom and Mess QR Pass card top)
    final idRect = tester.getRect(find.text('ID Pass'));
    final messRect = tester.getRect(find.text('Mess QR Pass'));
    expect(messRect.top, greaterThan(idRect.bottom));
  });

  testWidgets('Digital ID flips smoothly between Student ID and Faculty Mentor', (tester) async {
    const profile = StudentProfile(
      uid: '23BCS00001',
      name: 'Sample Student',
      program: 'CS201::B.E. (CSE)',
      section: '23BCS_KRG-3B',
      semester: '6',
      batch: '2023',
      email: 'very.long.student.email@cumail.example.edu',
      mentorName: 'Dr. Sample Mentor',
      mentorEmail: 'mentor@example.edu',
      mentorPhone: '9000000000',
      mentorCabin: 'Block-C1-201',
    );
    final snap = AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 28, 10, 0),
      profile: profile,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: ProfileIdCardPage()),
      ),
    );
    await tester.pumpAndSettle();

    Opacity frontOpacity() => tester.widget<Opacity>(
          find.byKey(const ValueKey('digital-id-front-opacity')),
        );
    Opacity backOpacity() => tester.widget<Opacity>(
          find.byKey(const ValueKey('digital-id-back-opacity')),
        );

    expect(find.text('UNIFY · STUDENT ID'), findsOneWidget);
    expect(find.byType(Code128Barcode), findsOneWidget);
    expect(find.text('B.E. (CSE)'), findsWidgets);
    expect(find.textContaining('CS201::'), findsNothing);
    expect(find.text('23BCS_KRG-3B'), findsOneWidget);
    expect(frontOpacity().opacity, 1.0);
    expect(backOpacity().opacity, 0.0);

    await tester.tap(find.text('Sample Student'));
    await tester.pumpAndSettle();

    expect(frontOpacity().opacity, 0.0);
    expect(backOpacity().opacity, 1.0);
    expect(find.text('FACULTY MENTOR'), findsOneWidget);
    expect(find.text('Dr. Sample Mentor'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Email'), findsWidgets);
    expect(find.text('Copy Email'), findsOneWidget);

    await tester.tap(find.byTooltip('Show Student ID'));
    await tester.pumpAndSettle();
    expect(frontOpacity().opacity, 1.0);
    expect(backOpacity().opacity, 0.0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mess QR sheet opens from detached QR button cleanly without barcode', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.qr_code_2_rounded).last);
    await tester.pumpAndSettle();

    expect(find.byType(MessPassSheet), findsOneWidget);
    expect(find.text('Mess QR'), findsOneWidget);
    expect(find.text('Max Brightness'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.byType(Code128Barcode), findsNothing);
    expect(find.text('QR + Barcode'), findsNothing);
  });

  testWidgets('Attendance urgency groups at 360dp & 3-tab Subject Detail Hub', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final baseSnap = demoRes!.dataOrNull!;
    // Build deterministic timetable slots across Mon-Sat for 23CST-910 so Predictor has upcoming cards
    final upcomingSlots = [
      for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'])
        TimetableSlot(
          dayOfWeek: d,
          startTime: '10:00',
          endTime: '10:50',
          subjectCode: '23CST-910',
          subjectName: 'Cloud Computing',
          room: 'Room Block-B1-202',
          teacherName: 'Faculty Sample',
          group: 'G1',
          sessionType: 'L',
        ),
    ];
    final snap = baseSnap.copyWith(
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CST-910',
          subjectName: 'Cloud Computing',
          delivered: 20,
          attended: 14, // 70.0%
          type: 'L',
        ),
        SubjectAttendance(
          subjectCode: '23CST-911',
          subjectName: 'Project Seminar',
          delivered: 0,
          attended: 0,
          type: 'P',
        ),
      ],
      timetable: upcomingSlots,
      lectures: const [
        LectureEntry(
          subjectCode: '23CST-910',
          date: '2026-12-28',
          timeSlot: '13:40 - 14:30',
          status: LectureStatus.present,
          topic: 'Containers',
          room: 'Room Block-C1-201',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Attendance'));
    await tester.pumpAndSettle();

    expect(find.text('All (2)'), findsOneWidget);
    expect(find.text('Short (1)'), findsOneWidget);
    expect(find.text('Safe (0)'), findsOneWidget);
    expect(find.text('NEEDS ATTENTION · 1'), findsOneWidget);
    expect(find.text('NOT STARTED · 1'), findsOneWidget);
    expect(find.text('No classes'), findsOneWidget);
    expect(find.byType(CuGoalTickProgressBar), findsNWidgets(2));
    // Search collapsed by default, zero per-row eye icons
    expect(find.text('Search subjects'), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    expect(find.byIcon(Icons.visibility_outlined), findsNothing);

    // Toggle expandable search
    await tester.tap(find.byTooltip('Search subjects'));
    await tester.pumpAndSettle();
    expect(find.text('Search subjects'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();

    // Open Subject Detail Hub for Cloud Computing
    await tester.tap(find.text('Cloud Computing'));
    await tester.pumpAndSettle();

    expect(find.text('Predictor'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Course Plan'), findsOneWidget);
    // Clean header card without mini ring
    expect(find.text('70.0%'), findsOneWidget);
    expect(find.textContaining('14 / 20 · Need'), findsOneWidget);
    // Trajectory card, Tick-Ruler scrubber (0..30d) & Scheduled Classes inset list
    expect(find.text('ATTENDANCE TRAJECTORY'), findsOneWidget);
    final scrubber = tester.widget<HorizonRulerScrubber>(
      find.byType(HorizonRulerScrubber),
    );
    expect(scrubber.minDays, 0);
    expect(scrubber.maxDays, 30);
    expect(find.text('14 days'), findsOneWidget);
    expect(find.text('0 Absent'), findsOneWidget);
    expect(find.text('0 Leave'), findsOneWidget);

    final detailList = find.descendant(
      of: find.byType(SubjectDetailPage),
      matching: find.byType(ListView),
    );
    await tester.drag(detailList, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('SCHEDULED CLASSES'), findsOneWidget);

    // Direct P | A | L tap: tap 'A' on first scheduled class -> 1 Absent
    await tester.tap(find.text('A').first);
    await tester.pumpAndSettle();
    await tester.drag(detailList, const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('1 Absent'), findsOneWidget);

    // Tap 'L' on first scheduled class -> strictly neutral (row stays 70.0%, 1 Leave)
    await tester.drag(detailList, const Offset(0, -320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('L').first);
    await tester.pumpAndSettle();
    // Header + first scheduled row both reflect unchanged 70.0%
    expect(find.text('70.0%'), findsWidgets);
    await tester.drag(detailList, const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(find.text('0 Absent'), findsOneWidget);
    expect(find.text('1 Leave'), findsOneWidget);
    expect(find.text('70.0%'), findsAtLeastNWidgets(2));

    // Tap Reset -> restores all classes to Present (0 Leave)
    await tester.drag(detailList, const Offset(0, -240));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.drag(detailList, const Offset(0, 240));
    await tester.pumpAndSettle();
    expect(find.text('0 Absent'), findsOneWidget);
    expect(find.text('0 Leave'), findsOneWidget);

    // Switch to History tab
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.drag(detailList, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.textContaining('Present (1)'), findsOneWidget);
    await tester.drag(detailList, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.textContaining('1:40 PM – 2:30 PM'), findsOneWidget);

    // Scroll back up and switch to Course Plan tab
    await tester.drag(detailList, const Offset(0, 560));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Course Plan'));
    await tester.pumpAndSettle();
    expect(find.text('Open Full Screen Viewer'), findsOneWidget);
    await tester.drag(detailList, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.text('SUBJECT SETTINGS'), findsOneWidget);
    expect(find.text('Attendance Goal'), findsOneWidget);
    expect(find.text('Mute from Overall %'), findsOneWidget);
  });

  testWidgets('WeeklyMessMenuSheet renders unified and Boys/Girls split meals at 360dp', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final sampleMenu = WeeklyMessMenu.fromJson({
      'version': 1,
      'weekOf': '2026-12-28',
      'days': {
        for (final d in WeeklyMessMenu.weekdayKeys)
          d: d == 'tuesday'
              ? {
                  'breakfast': 'Poha, Jalebi, Tea',
                  'lunch': 'Kadhi Pakora, Rice, Roti',
                  'snacks': 'Veg Macaroni, Tea',
                  'dinner': 'Dal Makhani, Pulao',
                }
              : {
                  'breakfast': 'Aloo Paratha, Curd, Tea',
                  'lunch': 'Rajma, Jeera Rice, Roti',
                  'snacks': {
                    'boys': 'Samosa, Tea',
                    'girls': 'Bread Pakora, Tea',
                  },
                  'dinner': 'Paneer Butter Masala, Dal',
                },
      },
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                messMenu: sampleMenu,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: WeeklyMessMenuSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mess Menu'), findsOneWidget);
    expect(find.text('Week of 28 Dec'), findsOneWidget);

    // Select Monday -> split snacks renders both Boys and Girls tags cleanly
    await tester.tap(find.text('Mon'));
    await tester.pumpAndSettle();
    expect(find.text('Aloo Paratha, Curd, Tea'), findsOneWidget);
    expect(find.text('Boys'), findsOneWidget);
    expect(find.text('Girls'), findsOneWidget);
    expect(find.text('Samosa, Tea'), findsOneWidget);
    expect(find.text('Bread Pakora, Tea'), findsOneWidget);

    // Select Tuesday -> unified snacks collapses cleanly with no split tags
    await tester.tap(find.text('Tue'));
    await tester.pumpAndSettle();
    expect(find.text('Veg Macaroni, Tea'), findsOneWidget);
    expect(find.text('Boys'), findsNothing);
    expect(find.text('Girls'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MessPassSheet shows On the Menu strip for unified and split meals at 360dp', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;

    for (final isSplit in [false, true]) {
      final menu = WeeklyMessMenu.fromJson({
        'version': 1,
        'weekOf': '2026-12-28',
        'days': {
          for (final d in WeeklyMessMenu.weekdayKeys)
            d: {
              'breakfast': isSplit
                  ? {'boys': 'Aloo Paratha, Tea', 'girls': 'Poha, Tea'}
                  : 'Aloo Paratha, Curd, Tea',
              'lunch': isSplit
                  ? {'boys': 'Rajma, Rice', 'girls': 'Kadhi, Rice'}
                  : 'Rajma, Jeera Rice',
              'snacks': isSplit
                  ? {'boys': 'Samosa, Tea', 'girls': 'Bread Pakora, Tea'}
                  : 'Veg Sandwich, Tea',
              'dinner': isSplit
                  ? {'boys': 'Dal Makhani, Roti', 'girls': 'Matar Paneer, Roti'}
                  : 'Paneer Butter Masala, Dal',
            },
        },
      });

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('mess-strip-$isSplit'),
          overrides: [
            appControllerProvider.overrideWith(
              (_) => _TestAppController(
                AppState(
                  isInitialized: true,
                  bundle: PortalBundle.cuimsDefault(),
                  snapshot: snap,
                  messMenu: menu,
                  preferences: const AppPreferences(portalId: 'cuims_mohali'),
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: MessPassSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('Week'), findsOneWidget);
      expect(find.text('Boys'), isSplit ? findsOneWidget : findsNothing);
      expect(find.text('Girls'), isSplit ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('FirstLoginSyncView interactive 4-card setup advances, saves prefs & supports smart handoff at 360dp & 393dp', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final width in [360.0, 393.0]) {
      tester.view.physicalSize = Size(width, 852);
      tester.view.devicePixelRatio = 1.0;

      AppPreferences prefs = const AppPreferences();
      var completed = 0;

      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('setup-4card-$width'),
          theme: CuTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: FirstLoginSyncView(
                stage: 'Verifying session…',
                progress: 0.25,
                phase1Complete: false,
                preferences: prefs,
                onUpdatePreferences: (next) => prefs = next,
                onCompleteSetup: () => completed++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Frame-0 pinned chrome: Dynamic Island pill, step dots & Skip are all
      // visible immediately alongside Card 1; rotating tips removed.
      expect(find.text('Verifying session…'), findsOneWidget);
      expect(find.text('TIP'), findsNothing);
      expect(find.text("What's your attendance target?"), findsOneWidget);
      final dotsFinder = find.byKey(const ValueKey('setup-step-dots'));
      expect(dotsFinder, findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      final initialDotsY = tester.getTopLeft(dotsFinder).dy;

      // Card 1 starts unselected with a subtle Preferred badge.
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
      expect(find.text('Preferred'), findsOneWidget);

      await tester.tap(find.text('80% (Safe)'));
      await tester.pumpAndSettle();
      expect(prefs.targetAttendance, 80.0);
      expect(tester.getTopLeft(dotsFinder).dy, equals(initialDotsY));

      expect(find.text('Where do you stay?'), findsOneWidget);
      // Card 2 starts unselected with zero Preferred bias (3-option card: 0.0dp shift).
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
      expect(find.text('Preferred'), findsNothing);
      await tester.tap(find.text('Day Scholar'));
      await tester.pumpAndSettle();
      expect(prefs.stayMode, 'dayScholar');
      expect(tester.getTopLeft(dotsFinder).dy, equals(initialDotsY));

      expect(find.text('Choose your vibe'), findsOneWidget);
      // Card 3 starts unselected with Preferred badge on System (NOT AMOLED Black).
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
      expect(find.text('Preferred'), findsOneWidget);
      final systemRow = find.ancestor(
        of: find.text('System'),
        matching: find.byType(Row),
      );
      final amoledRow = find.ancestor(
        of: find.text('AMOLED Black'),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: systemRow, matching: find.text('Preferred')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: amoledRow, matching: find.text('Preferred')),
        findsNothing,
      );
      await tester.tap(find.text('AMOLED Black'));
      await tester.pumpAndSettle();
      expect(prefs.themeChoice, AppThemeChoice.amoled);
      expect(tester.getTopLeft(dotsFinder).dy, equals(initialDotsY));

      expect(find.text('Remind me before classes?'), findsOneWidget);
      // Card 4 starts unselected with Preferred badge on 10 min before (3-option card: 0.0dp shift).
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
      expect(find.text('Preferred'), findsOneWidget);
      await tester.tap(find.text('15 min before'));
      await tester.pumpAndSettle();
      expect(prefs.classRemindersEnabled, isTrue);
      expect(prefs.classReminderMinutes, 15);
      expect(completed, 1);

      // Finished cards before Phase 1 completes -> shows Almost ready…
      expect(find.text('Almost ready…'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Skip preserves existing defaults without forcing overrides.
      var skippedPrefs = const AppPreferences(targetAttendance: 82.0, stayMode: 'girls');
      var skipDone = 0;
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('setup-skip-$width'),
          theme: CuTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: FirstLoginSyncView(
                stage: 'Syncing attendance…',
                progress: 0.5,
                phase1Complete: false,
                preferences: skippedPrefs,
                onUpdatePreferences: (next) => skippedPrefs = next,
                onCompleteSetup: () => skipDone++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(skipDone, 1);
      expect(skippedPrefs.targetAttendance, 82.0);
      expect(skippedPrefs.stayMode, 'girls');

      // Phase 1 completes while user is still on cards -> shows Workspace Ready ✓ & Enter Unify →
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('setup-ready-$width'),
          theme: CuTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: FirstLoginSyncView(
                stage: 'Workspace Ready ✓',
                progress: 1.0,
                phase1Complete: true,
                preferences: const AppPreferences(),
                onCompleteSetup: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Workspace Ready ✓'), findsOneWidget);
      expect(find.text('Enter Unify →'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // Normal-mode (animations enabled) smoke check pumps through aurora mesh,
    // Card 1 glide (320ms), checkmark pop (140ms) & single-axis PageView rail (380ms).
    await tester.pumpWidget(
      MaterialApp(
        theme: CuTheme.amoled(),
        home: const Scaffold(
          body: FirstLoginSyncView(
            stage: 'Syncing timetable…',
            progress: 0.65,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    expect(find.text('Preferred'), findsOneWidget);
    final normDotsY =
        tester.getTopLeft(find.byKey(const ValueKey('setup-step-dots'))).dy;
    await tester.tap(find.text('75% (CU Min)'));
    await tester.pump(const Duration(milliseconds: 110));
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    // Mid single-axis PageView glide + settle
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Where do you stay?'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('setup-step-dots'))).dy,
      equals(normDotsY),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Adaptive TextPainter dock sizes Home tighter than Attendance & hides QR button for Day Scholars', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final baseSnap = demoRes!.dataOrNull!;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;

    // 1. Hostel resident: QR button visible, pill width measured tighter for Home than Attendance.
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('dock-adaptive-hostel'),
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: baseSnap,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  stayMode: 'boys',
                ),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.qr_code_2_rounded), findsOneWidget);
    final homeW = tester.getSize(find.bySemanticsLabel('Home').last).width;

    await tester.tap(find.bySemanticsLabel('Attendance').last);
    await tester.pumpAndSettle();
    final attendanceW =
        tester.getSize(find.bySemanticsLabel('Attendance').last).width;
    expect(attendanceW, greaterThan(homeW));
    expect(tester.takeException(), isNull);

    // 2. Day Scholar: detached Mess QR button hidden completely; MessPassSheet locked with Digital ID shortcut.
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('dock-adaptive-dayscholar'),
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: baseSnap,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  stayMode: 'dayScholar',
                ),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.qr_code_2_rounded), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('mess-locked-dayscholar'),
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: baseSnap,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  stayMode: 'dayScholar',
                ),
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: MessPassSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hostel residents only'), findsOneWidget);
    expect(find.text('Open Digital ID'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('WeeklyMessMenu parses Admin Studio schema (notice, custom timings & Your Mess ordering)', (tester) async {
    final adminJson = <String, dynamic>{
      'version': 1,
      'weekOf': '2026-12-28',
      'updatedAt': '2026-12-29T15:30:00+05:30',
      'notice': 'Special Dinner Friday',
      'timings': {
        'breakfast': {'start': '07:15', 'end': '09:15'},
        'lunch': {'start': '12:00', 'end': '14:30'},
        'snacks': {'start': '16:30', 'end': '18:00'},
        'dinner': {'start': '19:30', 'end': '21:30'},
      },
      'weekendTimings': {
        'breakfast': {'start': '08:15', 'end': '10:15'},
        'lunch': {'start': '12:30', 'end': '14:30'},
        'snacks': {'start': '16:30', 'end': '18:00'},
        'dinner': {'start': '19:30', 'end': '21:30'},
      },
      'days': {
        'monday': {
          'breakfast': 'Aloo Paratha, Curd',
          'lunch': 'Rajma, Rice',
          'snacks': {'boys': 'Samosa, Tea', 'girls': 'Bread Pakora, Tea'},
          'dinner': 'Paneer, Dal',
        },
      },
    };
    final parsed = WeeklyMessMenu.fromJson(adminJson);
    expect(parsed.isValid, isTrue);
    expect(parsed.notice, 'Special Dinner Friday');
    expect(parsed.timingForDay('breakfast', 0)?.start, '07:15');
    expect(parsed.timingForDay('breakfast', 6)?.start, '08:15');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                messMenu: parsed,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  stayMode: 'girls',
                ),
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: WeeklyMessMenuSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mon'));
    await tester.pumpAndSettle();

    expect(find.text('Special Dinner Friday'), findsOneWidget);
    expect(find.text('Your Mess'), findsOneWidget);
    final girlsY = tester.getTopLeft(find.text('Girls')).dy;
    final boysY = tester.getTopLeft(find.text('Boys')).dy;
    expect(girlsY, lessThan(boysY));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home omits top sync bar, Option C dock expands active pill & keeps inactive tabs icon-only at 360dp & 393dp', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final baseSnap = demoRes!.dataOrNull!;
    final safeAttendance = [
      for (final a in baseSnap.attendance)
        SubjectAttendance(
          subjectCode: a.subjectCode,
          subjectName: a.subjectName,
          delivered: 22,
          attended: 20,
          dutyLeave: a.dutyLeave,
          medicalLeave: a.medicalLeave,
          teacherName: a.teacherName,
          type: a.type,
          credits: a.credits,
          lastMarkedDate: a.lastMarkedDate,
          encryptCode: a.encryptCode,
        ),
    ];
    final safeSnap = baseSnap.copyWith(attendance: safeAttendance);

    for (final width in [360.0, 393.0]) {
      tester.view.physicalSize = Size(width, 852);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('dock-home-$width'),
          overrides: [
            appControllerProvider.overrideWith(
              (_) => _TestAppController(
                AppState(
                  isInitialized: true,
                  isSyncing: true,
                  syncStage: 'Syncing marks...',
                  syncProgress: 0.45,
                  bundle: PortalBundle.cuimsDefault(),
                  snapshot: safeSnap,
                  preferences: const AppPreferences(portalId: 'cuims_mohali'),
                ),
              ),
            ),
          ],
          child: const CuPulseApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // No clunky top full-width LinearProgressIndicator or Syncing marks... banner.
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Syncing marks...'), findsNothing);
      expect(find.textContaining('SYNCING'), findsOneWidget);
      expect(find.text('All subjects on track'), findsOneWidget);
      expect(find.text('All subjects meet attendance goals'), findsNothing);
      expect(find.text('All Safe'), findsOneWidget);

      // Option C: active 'Home' displays label; inactive tabs are icon-only with Semantics.
      expect(find.text('Home'), findsWidgets);
      for (final inactive in ['Attendance', 'Timetable', 'Academics', 'More']) {
        expect(find.bySemanticsLabel(inactive), findsOneWidget);
        expect(find.text(inactive), findsNothing);
      }

      // Tap Attendance -> expands Attendance pill (10-char label) cleanly, collapses Home.
      await tester.tap(find.bySemanticsLabel('Attendance'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Attendance'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('CuAnimatedRefreshButton spins when loading, handles taps & flashes checkmark on completion', (tester) async {
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: CuTheme.light(),
        home: Scaffold(
          body: Center(
            child: CuAnimatedRefreshButton(
              isLoading: false,
              completedSeq: 0,
              onPressed: () => taps++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    expect(find.byKey(const ValueKey('refresh-spin')), findsNothing);

    await tester.tap(find.byType(CuAnimatedRefreshButton));
    await tester.pump();
    expect(taps, 1);

    // Loading state spins via RotationTransition.
    await tester.pumpWidget(
      MaterialApp(
        theme: CuTheme.light(),
        home: Scaffold(
          body: Center(
            child: CuAnimatedRefreshButton(
              isLoading: true,
              completedSeq: 0,
              onPressed: () => taps++,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('refresh-spin')), findsOneWidget);

    // Completing fresh flashes the green checkmark briefly, then returns to idle.
    await tester.pumpWidget(
      MaterialApp(
        theme: CuTheme.light(),
        home: Scaffold(
          body: Center(
            child: CuAnimatedRefreshButton(
              isLoading: false,
              completedSeq: 1,
              onPressed: () => taps++,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MainShell suppresses red cooldown banner while keeping manual refresh smooth', (tester) async {
    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    final testCtrl = _TestAppController(
      AppState(
        isInitialized: true,
        bundle: PortalBundle.cuimsDefault(),
        snapshot: snap,
        preferences: const AppPreferences(portalId: 'cuims_mohali'),
        errorMessage: 'Recently synced. Please wait 45s before refreshing again.',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith((_) => testCtrl),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Recently synced. Please wait'),
      findsNothing,
    );
    expect(find.byIcon(Icons.error_outline_rounded), findsNothing);

    // Calling refreshSnapshot twice within cooldown settles cleanly with zero red error.
    await tester.runAsync(() async {
      await testCtrl.refreshSnapshot();
      await testCtrl.refreshSnapshot();
    });
    await tester.pump(const Duration(milliseconds: 100));
    expect(testCtrl.state.errorMessage, isNull);
    expect(find.textContaining('Recently synced. Please wait'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Redesigned Exam Date Sheet shows stage badges, Room TBA->confirmed, silent smart matcher & no Important Messages UI at 360dp & 393dp', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final futureA = now.add(const Duration(days: 5));
    final futureB = now.add(const Duration(days: 7));
    String fmtDate(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    // Mix of upcoming (with & without confirmed room) + past Nov/Dec 2026 exams
    final mixedExams = [
      ExamScheduleEntry(
        subjectCode: '25CSX-301',
        subjectName: 'DISTRIBUTED SYSTEMS',
        date: fmtDate(futureA),
        timeSlot: '09:30',
        room: 'B4',
        seatNo: '14',
        category: 'Final',
      ),
      ExamScheduleEntry(
        subjectCode: '25CSX-302',
        subjectName: 'CLOUD COMPUTING',
        date: fmtDate(futureB),
        timeSlot: '13:30',
        room: 'C1',
        seatNo: '22',
        category: 'MST-1 · Reappear',
      ),
      const ExamScheduleEntry(
        subjectCode: '25CSX-101',
        subjectName: 'DATA STRUCTURES AND ALGORITHMS',
        date: '10 Dec 2026',
        timeSlot: '13:30',
        room: 'B4',
        seatNo: '30',
        category: 'Final',
      ),
      const ExamScheduleEntry(
        subjectCode: '25CSX-103',
        subjectName: 'COMPUTER NETWORKS CBT',
        date: '07 Dec\u00A02026',
        timeSlot: '13:30',
        room: 'Online Exam Link (Block no.- C3)',
        seatNo: '24',
        category: 'Final',
      ),
    ];

    final impMessages = [
      'Pending Documents: Submit migration certificate at Block-B1 (Room No.208).',
      'Hostel Notice: Maintenance at Room No. 404 today.',
      'Library Notice: Return books near Room 102.',
      'Fee Notice: Pay semester fee at Room 110.',
      // Conflicting date for 25CSX-302 -> MUST be rejected!
      'Exam seating notice: 25CSX-302 Cloud Computing on 01 Jan 2025 in Room No. 999.',
      // Valid code + matching date for 25CSX-301 -> MUST match Room 305!
      'Exam seating notice: 25CSX-301 Distributed Systems on ${fmtDate(futureA)} will be held in Room No. 305, Block B4.',
    ];

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!.copyWith(dateSheet: mixedExams);

    for (final width in [360.0, 393.0]) {
      tester.view.physicalSize = Size(width, 852);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('datesheet-3j-$width'),
          overrides: [
            appControllerProvider.overrideWith(
              (_) => _TestAppController(
                AppState(
                  isInitialized: true,
                  bundle: PortalBundle.cuimsDefault(),
                  snapshot: snap,
                  importantMessages: impMessages,
                  preferences: const AppPreferences(portalId: 'cuims_mohali'),
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: DateSheetPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Upcoming + Completed sections, zero Important Messages card/button/hint text
      expect(find.text('UPCOMING'), findsOneWidget);
      expect(find.text('COMPLETED'), findsOneWidget);
      expect(find.text('NEXT EXAM'), findsOneWidget);
      expect(find.textContaining('Important Messages'), findsNothing);
      expect(find.textContaining('Exam only'), findsNothing);
      expect(find.textContaining('Room shared 1–2 days before exam'), findsNothing);

      // Exam stage & qualifier badges
      expect(find.text('Final'), findsWidgets);
      expect(find.text('MST-1'), findsOneWidget);
      expect(find.text('Reappear'), findsOneWidget);

      // Block / Slot / Mode chips — never "Room B4" or "Seat 30"
      expect(find.text('Block B4'), findsWidgets);
      expect(find.text('Block C3'), findsOneWidget);
      expect(find.text('Slot 30'), findsOneWidget);
      expect(find.textContaining('· Offline'), findsWidgets);
      expect(find.textContaining('· CBT'), findsOneWidget);
      expect(find.text('Room B4'), findsNothing);
      expect(find.text('Seat 30'), findsNothing);

      // Confirmed Room 305 on 25CSX-301, Room: TBA on unmatched upcoming 25CSX-302,
      // and zero boilerplate/conflicting-date leaks (no 208, 404, 102, 110, 999)
      expect(find.text('Room 305'), findsOneWidget);
      expect(find.text('Room: TBA'), findsOneWidget);
      expect(find.textContaining('Room 208'), findsNothing);
      expect(find.textContaining('Room 404'), findsNothing);
      expect(find.textContaining('Room 999'), findsNothing);
      expect(tester.takeException(), isNull);
    }

    // Pure multi-signal matcher checks (including Hall/Lab + date conflict rejection)
    final matched = matchExamRooms(mixedExams, impMessages);
    expect(matched.keys, equals(['25CSX301']));
    expect(matched['25CSX301']!.roomChipLabel, 'Room 305');
    expect(matched['25CSX301']!.block, 'Block B4');

    // Completed exam without a match suppresses Room: TBA
    expect(examRoomDisplayLabel(null, isCompleted: true), isEmpty);
    expect(examRoomDisplayLabel(null, isCompleted: false), 'Room: TBA');

    // Name + date match without course code extracts Hall prefix cleanly
    final hallMatch = matchExamRooms(
      [mixedExams[1]],
      ['Exam seating: Cloud Computing on ${fmtDate(futureB)} in Hall A2, Block C2.'],
    );
    expect(hallMatch['25CSX302']?.roomChipLabel, 'Hall A2');
    expect(hallMatch['25CSX302']?.block, 'Block C2');
  });

  testWidgets('Settings hides Sync Diagnostics row & reveals it on 5-tap footer easter egg', (tester) async {
    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(portalId: 'cuims_mohali'),
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sync Diagnostics & Rate Guard'), findsNothing);
    // Scroll to footer and tap 5 times -> diagnostics sheet opens
    await tester.scrollUntilVisible(
      find.textContaining('Unify · Unified Campus Hub'),
      250,
    );
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.textContaining('Unify · Unified Campus Hub'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(find.text('Sync Diagnostics & Rate Guard'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('WeeklyMessMenu split rows wrap full dish text without ellipsis at 360dp', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const longDish = 'Samosa, Green Chutney, Ginger Masala Tea & Fresh Biscuits';
    final menu = WeeklyMessMenu.fromJson({
      'version': 1,
      'weekOf': '2026-12-28',
      'days': {
        'monday': {
          'snacks': {'boys': longDish, 'girls': 'Bread Pakora, Tomato Ketchup, Tea'},
        },
      },
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                messMenu: menu,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  stayMode: 'boys',
                ),
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: WeeklyMessMenuSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mon'));
    await tester.pumpAndSettle();

    final dishText = tester.widget<Text>(find.text(longDish));
    expect(dishText.softWrap, isTrue);
    expect(dishText.maxLines, isNull);
    expect(dishText.overflow, isNot(TextOverflow.ellipsis));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pass 3N clean 220ms cold-boot FadeTransition with deferred post-boot tasks at 360dp & 393dp', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;

    for (final width in [360.0, 393.0]) {
      tester.view.physicalSize = Size(width, 852);
      tester.view.devicePixelRatio = 1.0;

      final bootCtrl = _BootTestAppController(
        const AppState(isInitialized: false),
        AppState(
          isInitialized: true,
          bundle: PortalBundle.cuimsDefault(),
          snapshot: snap,
          preferences: const AppPreferences(
            portalId: 'cuims_mohali',
            stayMode: 'boys',
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('boot-3n-$width'),
          overrides: [
            appControllerProvider.overrideWith((_) => bootCtrl),
          ],
          child: const CuPulseApp(),
        ),
      );

      // MainShell mounts silently behind UnifyBootScreen while post-boot tasks stay deferred.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(MainShell), findsOneWidget);
      expect(find.byKey(const ValueKey('boot-fade-transition')), findsOneWidget);
      expect(bootCtrl.postBootCalls, 0);

      // Verify zero Home/Dock entrance choreography wrappers exist.
      expect(find.byKey(const ValueKey('home-unified-plane')), findsNothing);
      expect(find.byKey(const ValueKey('liquid-dock-transform')), findsNothing);

      // Advance past UnifyBootScreen (1150ms) into the 220ms FadeTransition.
      await tester.pump(const Duration(milliseconds: 1120));
      await tester.pump(const Duration(milliseconds: 80));

      final ignore = tester.widget<IgnorePointer>(
        find.byKey(const ValueKey('boot-fade-ignore')),
      );
      expect(ignore.ignoring, isTrue);

      final fade = tester.widget<FadeTransition>(
        find.byKey(const ValueKey('boot-fade-transition')),
      );
      expect(fade.opacity.value, lessThan(1.0));
      expect(fade.opacity.value, greaterThan(0.0));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('boot-fade-transition')),
          matching: find.byKey(const ValueKey('boot-exit-scale')),
        ),
        findsNothing,
      );

      // Complete 220ms fade -> UnifyBootScreen removed & deferred post-boot tasks fire once.
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('boot-fade-transition')), findsNothing);
      expect(bootCtrl.postBootCalls, 1);
      expect(tester.takeException(), isNull);

      // Tab switch stays instant with zero replay or exceptions.
      await tester.tap(find.bySemanticsLabel('Attendance').last);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Home').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // Reduced-motion cold boot removes UnifyBootScreen immediately.
    final reducedCtrl = _BootTestAppController(
      const AppState(isInitialized: false),
      AppState(
        isInitialized: true,
        bundle: PortalBundle.cuimsDefault(),
        snapshot: snap,
        preferences: const AppPreferences(
          portalId: 'cuims_mohali',
          stayMode: 'boys',
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('boot-3n-reduced'),
        overrides: [
          appControllerProvider.overrideWith((_) => reducedCtrl),
        ],
        child: const MediaQuery(
          data: MediaQueryData(size: Size(393, 852), disableAnimations: true),
          child: CuPulseApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('boot-fade-transition')), findsNothing);
    expect(reducedCtrl.postBootCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MessBarcodePage renders large scannable QR without duplicate title at 360dp & 393dp', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;

    for (final width in [360.0, 393.0]) {
      tester.view.physicalSize = Size(width, 852);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('barcode-3n-$width'),
          overrides: [
            appControllerProvider.overrideWith(
              (_) => _TestAppController(
                AppState(
                  isInitialized: true,
                  bundle: PortalBundle.cuimsDefault(),
                  snapshot: snap,
                  preferences: const AppPreferences(
                    portalId: 'cuims_mohali',
                    stayMode: 'boys',
                  ),
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: MessBarcodePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only the AppBar shows "Mess Meal Code" (no duplicate inside white card).
      expect(find.text('Mess Meal Code'), findsOneWidget);
      final qrSize = tester.getSize(find.byType(QrImageView));
      if (width >= 393.0) {
        expect(qrSize.width, greaterThanOrEqualTo(220.0));
      } else {
        expect(qrSize.width, greaterThanOrEqualTo(200.0));
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('MessPassSheet shows BlurredShimmerQrPlaceholder (no UID fallback QR), Retry, Day Scholar lock & wraps ON THE MENU', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.physicalSize = const Size(360, 820);
    tester.view.devicePixelRatio = 1.0;

    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    final longMenu = WeeklyMessMenu.fromJson({
      'version': 1,
      'weekOf': '2026-12-28',
      'days': {
        for (final d in WeeklyMessMenu.weekdayKeys)
          d: {
            'breakfast': 'Stuffed Paneer Paratha with Fresh Butter, Curd & Hot Masala Tea',
            'lunch': 'Punjabi Rajma Masala, Jeera Steamed Rice, Boondi Raita & Papad',
            'snacks': 'Crispy Vegetable Cutlet with Mint Chutney & Cardamom Tea',
            'dinner': 'Shahi Paneer, Dal Makhani, Butter Tandoori Roti & Gulab Jamun',
          },
      },
    });

    // 1. Slow/in-flight live fetch -> blurred shimmer placeholder, zero fake UID QR
    final pending = Completer<PortalResult<MessBarcodeToken>>();
    final loadingCtrl = _ControllableMessController(
      AppState(
        isInitialized: true,
        bundle: PortalBundle.cuimsDefault(),
        snapshot: snap,
        messMenu: longMenu,
        preferences: const AppPreferences(portalId: 'cuims_mohali', stayMode: 'boys'),
      ),
      () => pending.future,
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('sheet-loading'),
        overrides: [appControllerProvider.overrideWith((_) => loadingCtrl)],
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: Size(360, 820), disableAnimations: true),
            child: Scaffold(body: MessPassSheet()),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(BlurredShimmerQrPlaceholder), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Offline cached pass'), findsNothing);
    expect(find.text('Fetching live pass…'), findsWidgets);
    expect(tester.takeException(), isNull);

    // 2. Fetch failure -> Pass not loaded + Tap to Retry re-triggers fetch
    final failCtrl = _ControllableMessController(
      AppState(
        isInitialized: true,
        bundle: PortalBundle.cuimsDefault(),
        snapshot: snap,
        messMenu: longMenu,
        preferences: const AppPreferences(portalId: 'cuims_mohali', stayMode: 'boys'),
      ),
      () async => const PortalErr(
        PortalFailure(code: PortalErrorCode.networkError, message: 'No connection'),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('sheet-fail'),
        overrides: [appControllerProvider.overrideWith((_) => failCtrl)],
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: Size(360, 820), disableAnimations: true),
            child: Scaffold(body: MessPassSheet()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BlurredShimmerQrPlaceholder), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text('Pass not loaded'), findsOneWidget);
    expect(find.text('Tap to Retry'), findsOneWidget);
    final beforeRetry = failCtrl.fetchCount;
    await tester.tap(find.text('Tap to Retry'));
    await tester.pumpAndSettle();
    expect(failCtrl.fetchCount, greaterThan(beforeRetry));

    // Menu strip allows wrapping across 2 lines (not single-line ellipsis)
    final menuDishText = tester.widget<Text>(
      find.descendant(
        of: find.byType(MessMenuDishLines),
        matching: find.byType(Text),
      ).first,
    );
    expect(menuDishText.maxLines, equals(2));
    expect(menuDishText.softWrap, isTrue);
    expect(tester.takeException(), isNull);

    // 3. Complete pending completer cleanly so test exits with zero leaks
    if (!pending.isCompleted) {
      pending.complete(
        const PortalErr(
          PortalFailure(code: PortalErrorCode.cancelled, message: 'Cancelled'),
        ),
      );
    }

    // 4. Day Scholar keeps lock screen (never shimmer placeholder)
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('sheet-day-scholar'),
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  stayMode: 'dayScholar',
                ),
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: MessPassSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hostel residents only'), findsOneWidget);
    expect(find.byType(BlurredShimmerQrPlaceholder), findsNothing);
  });

  testWidgets('Settings Remind before class picker updates preference and dims when off', (tester) async {
    final demoRes = await tester.runAsync(
      () => FakePortalAdapter().fetchFullSnapshot(),
    );
    final snap = demoRes!.dataOrNull!;
    final ctrl = _TestAppController(
      AppState(
        isInitialized: true,
        bundle: PortalBundle.cuimsDefault(),
        snapshot: snap,
        preferences: const AppPreferences(
          portalId: 'cuims_mohali',
          classRemindersEnabled: true,
          classReminderMinutes: 10,
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: const MaterialApp(
          home: SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Remind before class'), 250);
    await tester.pumpAndSettle();
    expect(find.text('10 min before'), findsOneWidget);

    await tester.tap(find.text('Remind before class'));
    await tester.pumpAndSettle();
    expect(find.text('5 min before'), findsOneWidget);
    expect(find.text('15 min before'), findsOneWidget);
    expect(find.text('30 min before'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);

    await tester.tap(find.text('15 min before'));
    await tester.pumpAndSettle();
    expect(ctrl.state.preferences.classReminderMinutes, 15);
    expect(find.text('15 min before'), findsOneWidget);

    // Turning Class Reminders off dims & disables the lead-time row
    await tester.scrollUntilVisible(
      find.text('Class Reminders'),
      -150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Class Reminders'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Class Reminders'));
    await tester.pumpAndSettle();
    expect(ctrl.state.preferences.classRemindersEnabled, isFalse);
    final rowOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.byKey(const ValueKey('settings-reminder-lead-row')),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(rowOpacity.opacity, lessThan(1.0));
    expect(tester.takeException(), isNull);
  });
}
