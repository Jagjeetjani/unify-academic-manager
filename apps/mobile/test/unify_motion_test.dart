import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/core/widgets/unify_motion.dart';
import 'package:cu_pulse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import 'support/fake_portal_adapter.dart';

class _MotionTestController extends AppController {
  _MotionTestController(AppState initial)
      : super(
          database: AcademicDatabase.openInMemory(
            FieldCipher(FieldCipher.generateRandomKey()),
          ),
        ) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  Future<void> loadSubjectLectures(String subjectCode) async {}
}

void main() {
  for (final disableAnimations in [false, true]) {
    final modeLabel = disableAnimations ? 'reduced-motion' : 'normal';

    testWidgets('Motion primitives behave cleanly in $modeLabel mode', (tester) async {
      var taps = 0;
      var longPresses = 0;
      var selectedIdx = 0;
      var dir = 1;

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 800),
              disableAnimations: disableAnimations,
            ),
            child: StatefulBuilder(
              builder: (_, setState) => Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      CuPressable(
                        onTap: () => taps++,
                        onLongPress: () => longPresses++,
                        enableHaptic: true,
                        child: const SizedBox(
                          height: 44,
                          width: double.infinity,
                          child: Center(child: Text('Press Me')),
                        ),
                      ),
                      CuAnimatedNumber(
                        value: selectedIdx == 0 ? 68.8 : 75.0,
                        builder: (_, v) => Text('${v.toStringAsFixed(1)}%'),
                      ),
                      const CuPulsingDot(color: Colors.green, size: 7),
                      CuSlidingThumb(
                        labels: const ['First', 'Second', 'Third'],
                        selectedIndex: selectedIdx,
                        onChanged: (i) => setState(() {
                          dir = i >= selectedIdx ? 1 : -1;
                          selectedIdx = i;
                        }),
                      ),
                      CuDirectionalSwitch(
                        direction: dir,
                        child: Text(
                          'View $selectedIdx',
                          key: ValueKey('view-$selectedIdx'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('68.8%'), findsOneWidget);
      expect(find.text('View 0'), findsOneWidget);

      await tester.tap(find.text('Press Me'));
      await tester.pumpAndSettle();
      expect(taps, 1);

      await tester.longPress(find.text('Press Me'));
      await tester.pumpAndSettle();
      expect(longPresses, 1);

      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();
      expect(find.text('75.0%'), findsOneWidget);
      expect(find.text('View 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('All major tabs render cleanly at 360dp under reduced-motion', (tester) async {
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
            (_) => _MotionTestController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
                snapshot: snap,
                preferences: const AppPreferences(
                  portalId: 'cuims_mohali',
                  themeChoice: AppThemeChoice.dark,
                ),
              ),
            ),
          ),
        ],
        child: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 800),
            disableAnimations: true,
          ),
          child: CuPulseApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsWidgets);
    expect(tester.takeException(), isNull);

    for (final tab in ['Attendance', 'Timetable', 'Academics', 'More']) {
      await tester.tap(find.bySemanticsLabel(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // Also switch Academics -> Results & GPA
    await tester.tap(find.bySemanticsLabel('Academics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Results & GPA'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
