import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/dashboard/dashboard_page.dart';
import 'package:cu_pulse/features/mess/mess_menu_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart' hide DayMessMenu;

class _FakeController extends AppController {
  _FakeController(AppState initial) {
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

AcademicSnapshot _snap() => AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 28, 12, 15),
      profile: const StudentProfile(uid: '23BCS00001', name: 'Sample User'),
      attendance: const [
        SubjectAttendance(
          subjectCode: '23CST-101',
          subjectName: 'Operating Systems',
          delivered: 20,
          attended: 17,
        ),
        SubjectAttendance(
          subjectCode: '23CST-102',
          subjectName: 'Computer Networks',
          delivered: 20,
          attended: 15,
        ),
      ],
      timetable: const [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '12:00',
          endTime: '12:50',
          subjectCode: '23CST-101',
          subjectName: 'Operating Systems',
          room: 'C1-208-A',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '13:40',
          endTime: '14:30',
          subjectCode: '23CST-102',
          subjectName: 'Computer Networks',
          room: 'C2-104',
        ),
      ],
      hostel: const HostelInfo(
        isAllocated: true,
        hostelName: 'Zakir',
        messName: 'Main Mess',
      ),
    );

const _messMenu = WeeklyMessMenu(
  version: 1,
  days: {
    'monday': DayMessMenu(
      lunch: MealMenuItem(
        unified: 'Rajma, Steamed Rice, Roti, Mixed Salad, Boondi Raita',
      ),
    ),
  },
);

void main() {
  for (final width in [360.0, 393.0]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets(
        'Home 2-card carousel matches snug intrinsic height with zero overflow at ${width.toInt()}dp @ ${scale}x',
        (tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          // Live class + Live Lunch overlap => 2-card carousel (Class 1, Mess 2)
          final twoCardCtrl = _FakeController(
            AppState(
              isInitialized: true,
              snapshot: _snap(),
              messMenu: _messMenu,
              preferences: const AppPreferences(stayMode: 'boys'),
            ),
          );

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('two-card-$width-$scale'),
              overrides: [appControllerProvider.overrideWith((_) => twoCardCtrl)],
              child: MaterialApp(
                theme: CuTheme.dark(),
                builder: (_, child) => MediaQuery(
                  data: MediaQueryData(
                    size: Size(width, 844),
                    disableAnimations: true,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: child!,
                ),
                home: DashboardPage(
                  nowOverride: DateTime(2026, 12, 28, 12, 15),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('home-hero-carousel')), findsOneWidget);
          final twoCardHeight =
              tester.getSize(find.byKey(const ValueKey('home-hero-carousel'))).height;
          expect(
            find.text('Next · Lunch (Ends 2:30 PM) · Rajma, Steamed Rice, Roti'),
            findsWidgets,
          );

          // Compare against 1-card Day Scholar state of the exact same live class
          final oneCardCtrl = _FakeController(
            AppState(
              isInitialized: true,
              snapshot: _snap(),
              messMenu: _messMenu,
              preferences: const AppPreferences(stayMode: 'dayScholar'),
            ),
          );

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('one-card-$width-$scale'),
              overrides: [appControllerProvider.overrideWith((_) => oneCardCtrl)],
              child: MaterialApp(
                theme: CuTheme.dark(),
                builder: (_, child) => MediaQuery(
                  data: MediaQueryData(
                    size: Size(width, 844),
                    disableAnimations: true,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: child!,
                ),
                home: DashboardPage(
                  nowOverride: DateTime(2026, 12, 28, 12, 15),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('home-hero-carousel')), findsNothing);
          final oneCardHeight =
              tester.getSize(find.byKey(const ValueKey('hero-card-class'))).height;

          // Snug parity: 2-card carousel matches 1-card intrinsic height (zero ~40-50dp dead void)
          expect((twoCardHeight - oneCardHeight).abs(), lessThanOrEqualTo(2.0));
          expect(
            find.text('Next · 50m break · 12:50 – 1:40 PM'),
            findsOneWidget,
          );
        },
      );
    }
  }
}
