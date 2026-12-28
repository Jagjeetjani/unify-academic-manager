import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/academics/widgets/internal_standing_card.dart';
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

  testWidgets('Academics Marks tab renders Internal Standing and inset accordions', (tester) async {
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

    expect(find.text('INTERNAL STANDING'), findsOneWidget);
    expect(find.text('Ranked Subjects'), findsOneWidget);
    expect(find.text('Highest ↓'), findsOneWidget);
    // Ranked Benchmark Chart displays full subject names, never raw codes
    expect(
      find.descendant(
        of: find.byType(InternalStandingCard),
        matching: find.text('Operating Systems'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(InternalStandingCard),
        matching: find.textContaining('23CSH-312'),
      ),
      findsNothing,
    );
    // All subjects start collapsed by default
    expect(find.text('MST 1'), findsNothing);

    // Toggle sort order to Needs Focus ↑
    await tester.tap(find.text('Highest ↓'));
    await tester.pumpAndSettle();
    expect(find.text('Needs Focus ↑'), findsOneWidget);

    // Scroll down so Subject Breakdown accordion row clears the floating dock overlay
    await tester.drag(find.text('INTERNAL STANDING'), const Offset(0, -340));
    await tester.pumpAndSettle();

    // Expand Operating Systems in the inset grouped accordion
    await tester.tap(find.textContaining('23CSH-312').first);
    await tester.pumpAndSettle();

    expect(find.text('MST 1'), findsOneWidget);
    expect(find.text('Assignment 1'), findsOneWidget);
    expect(find.textContaining('EST est. /58:'), findsOneWidget);
  });
}
