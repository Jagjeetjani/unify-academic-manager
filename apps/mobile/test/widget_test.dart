import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

class _TestAppController extends AppController {
  _TestAppController(AppState initial)
      : super(
          database: AcademicDatabase.openInMemory(
            FieldCipher(FieldCipher.generateRandomKey()),
          ),
        ) {
    state = initial;
  }

  @override
  Future<void> bootstrap() async {}
}

void main() {
  testWidgets('Onboarding screen renders minimal CU Pulse actions', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appControllerProvider.overrideWith(
            (_) => _TestAppController(
              AppState(
                isInitialized: true,
                bundle: PortalBundle.cuimsDefault(),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CU Pulse'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Demo Mode'), findsOneWidget);
  });

  testWidgets('Authenticated demo session renders minimal dashboard', (tester) async {
    final demoRes = await tester.runAsync(
      () => DemoPortalAdapter().fetchFullSnapshot(),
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
                preferences: const AppPreferences(portalId: 'cuims_demo'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Summary'), findsWidgets);
    expect(find.text('81.1%'), findsOneWidget);
    expect(find.text('100.0%'), findsNothing);
    expect(find.text('2 short'), findsOneWidget);
    expect(find.text('Attendance'), findsWidgets);
    expect(find.text('Timetable'), findsWidgets);
    expect(find.text('Academics'), findsWidgets);
  });

  testWidgets('Academics Marks tab renders Performance Radar and collapsible accordion', (tester) async {
    final demoRes = await tester.runAsync(
      () => DemoPortalAdapter().fetchFullSnapshot(),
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
                preferences: const AppPreferences(portalId: 'cuims_demo'),
              ),
            ),
          ),
        ],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Academics tab
    await tester.tap(find.text('Academics').last);
    await tester.pumpAndSettle();

    expect(find.text('Performance Radar'), findsOneWidget);
    // All subjects start collapsed by default
    expect(find.text('MST 1'), findsNothing);

    // Scroll down so Operating Systems clears the floating dock overlay
    await tester.drag(find.text('Performance Radar'), const Offset(0, -260));
    await tester.pumpAndSettle();

    // Tap Operating Systems card header to expand its components
    await tester.tap(find.text('Operating Systems (23CSH-312)'));
    await tester.pumpAndSettle();

    expect(find.text('MST 1'), findsOneWidget);
    expect(find.text('Assignment 1'), findsOneWidget);
  });
}
