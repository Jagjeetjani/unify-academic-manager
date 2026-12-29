import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/secure_credentials.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/campus/datesheet_page.dart';
import 'package:cu_pulse/features/campus/hostel_mess_page.dart';
import 'package:cu_pulse/features/campus/mess_barcode_page.dart';
import 'package:cu_pulse/features/campus/more_hub_page.dart';
import 'package:cu_pulse/features/dashboard/dashboard_page.dart';
import 'package:cu_pulse/features/mess/mess_menu_models.dart';
import 'package:cu_pulse/features/mess/mess_pass_helpers.dart';
import 'package:cu_pulse/features/mess/mess_pass_sheet.dart';
import 'package:cu_pulse/features/onboarding/first_login_sync_view.dart';
import 'package:cu_pulse/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart' hide DayMessMenu;

class _FakeCredentialsStore extends SecureCredentialsStore {
  bool clearedCreds = false;
  bool clearedCookies = false;

  @override
  Future<void> clearCuimsCredentials() async {
    clearedCreds = true;
  }

  @override
  Future<void> clearSessionCookies() async {
    clearedCookies = true;
  }
}

class _PassATestController extends AppController {
  _PassATestController(
    AppState initial, {
    this.barcodeResult,
    _FakeCredentialsStore? creds,
  }) : super(
          database: AcademicDatabase.openInMemory(
            FieldCipher(FieldCipher.generateRandomKey()),
          ),
          credentialsStore: creds ?? _FakeCredentialsStore(),
        ) {
    state = initial;
  }

  final PortalResult<MessBarcodeToken>? barcodeResult;
  int barcodeCalls = 0;

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  Future<void> refreshMessMenu({bool forceRefresh = false}) async {}

  @override
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode() async {
    barcodeCalls++;
    return barcodeResult ??
        const PortalErr(
          PortalFailure(
            code: PortalErrorCode.invalidCredentials,
            message: 'Password changed — Sign in again',
          ),
        );
  }
}

AcademicSnapshot _sampleSnap({
  String uid = '23BCS10001',
  String portalId = 'cuims_mohali',
}) =>
    AcademicSnapshot(
      portalId: portalId,
      fetchedAt: DateTime(2026, 12, 29, 10, 0),
      profile: StudentProfile(
        uid: uid,
        name: 'Sample Student',
        program: 'B.E. CSE',
        section: '23BCS-701',
      ),
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CSH-312',
          subjectName: 'Operating Systems',
          delivered: 20,
          attended: 13,
        ),
        SubjectAttendance(
          subjectCode: '23CSH-314',
          subjectName: 'Database Systems',
          delivered: 20,
          attended: 18,
        ),
      ],
      timetable: const [
        TimetableSlot(
          dayOfWeek: 'Tue',
          startTime: '09:30',
          endTime: '10:20',
          subjectCode: '23CSH-312',
          subjectName: 'Operating Systems',
          room: 'B1-304',
        ),
      ],
      dateSheet: const [
        ExamScheduleEntry(
          subjectCode: '23CSH-312',
          subjectName: 'Operating Systems',
          date: '10 Jan 2027',
          timeSlot: '09:30 AM - 11:00 AM',
          room: 'Block B4',
          seatNo: '30',
          category: 'Final',
        ),
      ],
      notices: const [
        NoticeItem(
          id: 'n1',
          title: 'Exam Room Allotment',
          body: 'MST-1 23CSH-312 Room 305 near Library Block',
          date: '2026-12-29',
          category: 'Important',
        ),
      ],
    );

WeeklyMessMenu _sampleMenu() => WeeklyMessMenu(
      version: 1,
      weekOf: '2026-12-28',
      days: {
        for (final key in WeeklyMessMenu.weekdayKeys)
          key: DayMessMenu(
            breakfast: MealMenuItem(unified: '$key Breakfast Paratha'),
            lunch: const MealMenuItem(unified: 'Rajma Chawal'),
            snacks: const MealMenuItem(
              boys: 'Boys Samosa & Tea',
              girls: 'Girls Bread Pakora & Tea',
            ),
            dinner: const MealMenuItem(unified: 'Paneer Curry, Roti'),
          ),
      },
    );

void main() {
  testWidgets('P0-1: MessPassSheet stops 5s polling on invalidCredentials', (tester) async {
    final ctrl = _PassATestController(
      AppState(
        isInitialized: true,
        snapshot: _sampleSnap(),
        messMenu: _sampleMenu(),
        preferences: const AppPreferences(
          portalId: 'cuims_mohali',
          stayMode: 'boys',
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: MaterialApp(
          theme: CuTheme.light(),
          home: const Scaffold(body: MessPassSheet()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Password changed — Sign in again'), findsOneWidget);
    expect(ctrl.barcodeCalls, 1);

    // Advance past 3 polling intervals (15s) — must NOT retry login/barcode.
    await tester.pump(const Duration(seconds: 16));
    expect(ctrl.barcodeCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('P0-1: MessBarcodePage stops 5s polling on invalidCredentials', (tester) async {
    final ctrl = _PassATestController(
      AppState(
        isInitialized: true,
        snapshot: _sampleSnap(),
        messMenu: _sampleMenu(),
        preferences: const AppPreferences(
          portalId: 'cuims_mohali',
          stayMode: 'boys',
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: MaterialApp(
          theme: CuTheme.light(),
          home: const MessBarcodePage(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Password changed — Sign in again'), findsOneWidget);
    expect(ctrl.barcodeCalls, 1);

    await tester.pump(const Duration(seconds: 16));
    expect(ctrl.barcodeCalls, 1);
    expect(tester.takeException(), isNull);
  });

  test('P0-2 & P0-3: signOut clears state cleanly and isSameStudentUid guards account switches', () async {
    final creds = _FakeCredentialsStore();
    final ctrl = _PassATestController(
      AppState(
        isInitialized: true,
        snapshot: _sampleSnap(uid: '23BCS10001'),
        savedUid: '23BCS10001',
        importantMessages: const ['Room 305 for 23CSH-312'],
        alerts: const [
          ChangeAlert(
            id: 'a1',
            category: 'Attendance',
            title: 'Update',
            body: 'Body',
            createdAtIso: '2026-12-29T10:00:00Z',
            isRead: false,
          ),
        ],
        readNoticeIds: const {'n1'},
        preferences: const AppPreferences(
          portalId: 'cuims_mohali',
          lastSyncChangesJson: [
            {'id': 'c1', 'kind': 'marksPosted', 'title': 'M', 'subtitle': 'S', 'route': '/academics', 'createdAtIso': '2026-12-29T10:00:00Z'},
          ],
          lastSyncChangesAtIso: '2026-12-29T10:00:00Z',
        ),
      ),
      creds: creds,
    );

    expect(AppController.isSameStudentUid(ctrl.state.snapshot, '23bcs10001'), isTrue);
    expect(AppController.isSameStudentUid(ctrl.state.snapshot, '23BCS22222'), isFalse);
    expect(AppController.isSameStudentUid(ctrl.state.snapshot, ''), isFalse);
    expect(AppController.isSameStudentUid(null, '23BCS10001'), isFalse);

    await ctrl.signOut(wipeLocalData: true);
    expect(creds.clearedCreds, isTrue);
    expect(creds.clearedCookies, isTrue);
    expect(ctrl.state.snapshot, isNull);
    expect(ctrl.state.alerts, isEmpty);
    expect(ctrl.state.readNoticeIds, isEmpty);
    expect(ctrl.state.importantMessages, isEmpty);
    expect(ctrl.state.savedUid, isEmpty);
    expect(ctrl.state.preferences.lastSyncChangesJson, isEmpty);
    expect(ctrl.state.messMenu, isNull);
  });

  test('P1-2: resolveActiveMealWindow marks isTomorrow after Dinner', () {
    final menu = _sampleMenu();
    final afterDinner = DateTime(2026, 12, 29, 22, 15); // Tuesday 10:15 PM
    final status = resolveActiveMealWindow(
      afterDinner,
      use24Hour: false,
      messMenu: menu,
    );
    expect(status.isActive, isFalse);
    expect(status.isTomorrow, isTrue);
    expect(status.mealName, 'Breakfast');
    final nextDate = status.isTomorrow
        ? afterDinner.add(const Duration(days: 1))
        : afterDinner;
    final dish = resolveMealItem(menu, nextDate, status.mealName);
    expect(dish?.unified, 'wednesday Breakfast Paratha');
  });

  testWidgets('P1-5: HostelMessPage & MoreHubPage hide live Mess QR/barcode for Day Scholars', (tester) async {
    final ctrl = _PassATestController(
      AppState(
        isInitialized: true,
        snapshot: _sampleSnap(),
        messMenu: _sampleMenu(),
        preferences: const AppPreferences(
          portalId: 'cuims_mohali',
          stayMode: 'dayScholar',
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: MaterialApp(theme: CuTheme.light(), home: const MoreHubPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mess QR Pass'), findsNothing);
    expect(find.text('Show QR'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: MaterialApp(theme: CuTheme.light(), home: const HostelMessPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Live Mess Meal Code'), findsNothing);
    expect(find.text('Week of 2026-12-28'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('P1-5: MessPassSheet displays Girls Your Mess row first when stayMode is girls', (tester) async {
    final menu = WeeklyMessMenu(
      version: 1,
      weekOf: '2026-12-28',
      days: {
        for (final key in WeeklyMessMenu.weekdayKeys)
          key: const DayMessMenu(
            breakfast: MealMenuItem(
              boys: 'Boys Aloo Paratha',
              girls: 'Girls Poha Special',
            ),
            lunch: MealMenuItem(
              boys: 'Boys Rajma Rice',
              girls: 'Girls Kadhi Rice',
            ),
            snacks: MealMenuItem(
              boys: 'Boys Samosa',
              girls: 'Girls Bread Pakora',
            ),
            dinner: MealMenuItem(
              boys: 'Boys Paneer',
              girls: 'Girls Malai Kofta',
            ),
          ),
      },
    );
    final ctrl = _PassATestController(
      AppState(
        isInitialized: true,
        snapshot: _sampleSnap(),
        messMenu: menu,
        preferences: const AppPreferences(
          portalId: 'cuims_mohali',
          stayMode: 'girls',
        ),
      ),
      barcodeResult: const PortalErr(
        PortalFailure(code: PortalErrorCode.networkError, message: 'Offline'),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: MaterialApp(
          theme: CuTheme.light(),
          home: const Scaffold(body: MessPassSheet()),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Your Mess'), findsOneWidget);
    expect(find.text('Girls'), findsOneWidget);
    expect(find.text('Boys'), findsOneWidget);
    final girlsY = tester.getTopLeft(find.text('Girls')).dy;
    final boysY = tester.getTopLeft(find.text('Boys')).dy;
    expect(girlsY, lessThan(boysY));
    expect(tester.takeException(), isNull);
  });

  test('P1-11: parseExamDateOnly, examModeLabel & narrowed boilerplate matcher', () {
    expect(parseExamDateOnly('31 Feb 2026'), isNull);
    expect(parseExamDateOnly('29 Feb 2028'), DateTime(2028, 2, 29));
    expect(
      examModeLabel(const ExamScheduleEntry(
        subjectCode: '23MKT-201',
        subjectName: 'Online Marketing Fundamentals',
        date: '10 Jan 2027',
        timeSlot: '09:30 - 11:00',
        room: 'Block C1',
        category: 'Final',
      )),
      'Offline',
    );
    expect(
      examModeLabel(const ExamScheduleEntry(
        subjectCode: '23CSH-202',
        subjectName: 'Algorithms',
        date: '12 Jan 2027',
        timeSlot: '09:30 - 11:00',
        room: 'Online-CBT',
        category: 'Final',
      )),
      'CBT',
    );
    final matches = matchExamRooms(
      const [
        ExamScheduleEntry(
          subjectCode: '23CSH-312',
          subjectName: 'Operating Systems',
          date: '10 Jan 2027',
          timeSlot: '09:30 - 11:00',
          room: 'Block B4',
          category: 'MST-1',
        ),
      ],
      const [
        'MST-1 23CSH-312 Room 305 near Library Block',
        'Library due must be cleared immediately',
      ],
    );
    expect(matches['23CSH312']?.roomChipLabel, 'Room 305');
  });

  group('Accessibility textScaler 1.3x sweep at 360dp', () {
    Future<void> pumpScaled(
      WidgetTester tester,
      Widget child,
      _PassATestController ctrl,
    ) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: CuTheme.light(),
            builder: (context, inner) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.3),
                disableAnimations: true,
              ),
              child: inner!,
            ),
            home: child,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('DashboardPage renders cleanly at 360dp @ 1.3x', (tester) async {
      final ctrl = _PassATestController(
        AppState(
          isInitialized: true,
          snapshot: _sampleSnap(),
          messMenu: _sampleMenu(),
          preferences: const AppPreferences(
            portalId: 'cuims_mohali',
            stayMode: 'boys',
          ),
        ),
      );
      await pumpScaled(tester, const DashboardPage(), ctrl);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DateSheetPage renders cleanly at 360dp @ 1.3x', (tester) async {
      final ctrl = _PassATestController(
        AppState(
          isInitialized: true,
          snapshot: _sampleSnap(),
          preferences: const AppPreferences(portalId: 'cuims_mohali'),
        ),
      );
      await pumpScaled(tester, const DateSheetPage(), ctrl);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MessPassSheet renders cleanly at 360dp @ 1.3x', (tester) async {
      final ctrl = _PassATestController(
        AppState(
          isInitialized: true,
          snapshot: _sampleSnap(),
          messMenu: _sampleMenu(),
          preferences: const AppPreferences(
            portalId: 'cuims_mohali',
            stayMode: 'girls',
          ),
        ),
        barcodeResult: const PortalErr(
          PortalFailure(code: PortalErrorCode.networkError, message: 'Offline'),
        ),
      );
      await pumpScaled(tester, const Scaffold(body: MessPassSheet()), ctrl);
      expect(tester.takeException(), isNull);
    });

    testWidgets('FirstLoginSyncView renders cleanly at 360dp @ 1.3x', (tester) async {
      final ctrl = _PassATestController(
        const AppState(isInitialized: true),
      );
      await pumpScaled(
        tester,
        const Scaffold(
          body: FirstLoginSyncView(
            stage: 'Syncing attendance…',
            progress: 0.5,
          ),
        ),
        ctrl,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('SettingsPage renders cleanly at 360dp @ 1.3x', (tester) async {
      final ctrl = _PassATestController(
        AppState(
          isInitialized: true,
          snapshot: _sampleSnap(),
          preferences: const AppPreferences(
            portalId: 'cuims_mohali',
            stayMode: 'boys',
          ),
        ),
      );
      await pumpScaled(tester, const SettingsPage(), ctrl);
      expect(tester.takeException(), isNull);
    });
  });
}
