import 'dart:io';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/app_ping_service.dart';
import 'package:cu_pulse/core/services/firebase_bootstrap.dart';
import 'package:cu_pulse/core/services/remote_config_service.dart';
import 'package:cu_pulse/features/campus/feedback_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('AppPingService', () {
    test('throttles to 1 write per day and sends zero PII', () async {
      final tmpDir = await Directory.systemTemp.createTemp('ping_test_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final stateFile = File(p.join(tmpDir.path, AppPingService.stateFileName));
      final writes = <(String, Map<String, Object>)>[];
      final svc = AppPingService(
        stateFile: stateFile,
        isCloudAvailable: () => true,
        platformResolver: () => 'ios',
        appVersion: '1.0.0',
        writer: (installId, payload) async {
          writes.add((installId, payload));
        },
      );

      final day1 = DateTime(2026, 12, 31, 10, 0);
      expect(await svc.pingIfNeeded(nowOverride: day1), isTrue);
      expect(writes, hasLength(1));

      // Second call on same day must be skipped (1-write/day invariant).
      expect(await svc.pingIfNeeded(nowOverride: DateTime(2026, 12, 31, 22, 0)), isFalse);
      expect(writes, hasLength(1));

      // Verify zero-PII payload keys.
      final (installId, payload) = writes.single;
      expect(installId.length, inInclusiveRange(16, 64));
      expect(
        payload.keys,
        unorderedEquals(['lastSeenDate', 'platform', 'appVersion', 'updatedAt']),
      );
      expect(payload['lastSeenDate'], '2026-12-31');
      expect(payload['platform'], 'ios');
      expect(payload['appVersion'], '1.0.0');

      // Next day triggers a single fresh write reusing the same anonymous installId.
      expect(await svc.pingIfNeeded(nowOverride: DateTime(2027, 1, 1, 9, 0)), isTrue);
      expect(writes, hasLength(2));
      expect(writes[1].$1, equals(installId));
      expect(writes[1].$2['lastSeenDate'], '2027-01-01');
    });

    test('FeatureFlagsConfig parses duoEnabled and wrappedEnabled defaults cleanly', () {
      final legacy = FeatureFlagsConfig.tryParse(
        '{"maintenanceMode":false,"adsEnabled":false}',
      );
      expect(legacy.duoEnabled, isTrue);
      expect(legacy.wrappedEnabled, isTrue);
      expect(legacy.maintenanceMode, isFalse);

      final toggled = FeatureFlagsConfig.tryParse(
        '{"maintenanceMode":true,"duoEnabled":false,"wrappedEnabled":false}',
      );
      expect(toggled.maintenanceMode, isTrue);
      expect(toggled.duoEnabled, isFalse);
      expect(toggled.wrappedEnabled, isFalse);
    });
  });

  group('FeedbackSheet', () {
    testWidgets('validates min 4 chars and submits anonymous payload cleanly', (tester) async {
      Map<String, String>? captured;
      await tester.pumpWidget(
        MaterialApp(
          theme: CuTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showFeedbackSheet(
                  ctx,
                  submitter: ({
                    required category,
                    required message,
                    required platform,
                    required appVersion,
                  }) async {
                    captured = {
                      'category': category,
                      'message': message,
                      'platform': platform,
                      'appVersion': appVersion,
                    };
                  },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Rejects too-short input.
      await tester.enterText(find.byKey(const ValueKey('feedback-message-input')), 'hi');
      await tester.tap(find.byKey(const ValueKey('feedback-submit-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Please enter at least 4 characters.'), findsOneWidget);
      expect(captured, isNull);

      // Select category & submit valid message.
      await tester.tap(find.text('Mess Wrong'));
      await tester.enterText(
        find.byKey(const ValueKey('feedback-message-input')),
        'Dinner menu shows Rajma instead of Dal',
      );
      await tester.tap(find.byKey(const ValueKey('feedback-submit-btn')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!['category'], 'mess');
      expect(captured!['message'], 'Dinner menu shows Rajma instead of Dal');
      expect(captured!['platform'], isIn(['android', 'ios']));
      expect(captured!['appVersion'], kUnifyAppVersion);
      expect(find.text('Thanks! Feedback sent anonymously.'), findsOneWidget);
    });

    testWidgets(
      'opens on root navigator above floating nav bar and stays hittable with keyboard open',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1.0;
        tester.view.viewPadding = const FakeViewPadding(bottom: 34);
        tester.view.padding = const FakeViewPadding(bottom: 34);
        tester.view.viewInsets = FakeViewPadding.zero;
        addTearDown(tester.view.reset);

        var submitted = false;
        final rootNavKey = GlobalKey<NavigatorState>();
        final nestedNavKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: rootNavKey,
            theme: CuTheme.light(),
            home: Stack(
              children: [
                Navigator(
                  key: nestedNavKey,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (nestedCtx) => Scaffold(
                      body: Center(
                        child: ElevatedButton(
                          onPressed: () => showFeedbackSheet(
                            nestedCtx,
                            submitter: ({
                              required category,
                              required message,
                              required platform,
                              required appVersion,
                            }) async {
                              submitted = true;
                            },
                          ),
                          child: const Text('Launch Feedback'),
                        ),
                      ),
                    ),
                  ),
                ),
                // Floating bottom navigation bar mirroring MainShell.
                const Positioned(
                  left: 16,
                  right: 16,
                  bottom: 20,
                  child: SizedBox(
                    key: ValueKey('floating-nav-overlay'),
                    height: 64,
                    child: ColoredBox(color: Colors.black),
                  ),
                ),
              ],
            ),
          ),
        );

        await tester.tap(find.text('Launch Feedback'));
        await tester.pumpAndSettle();

        // Sheet must be mounted on root navigator (NOT nested tab navigator).
        final sheetFinder = find.byType(FeedbackSheet);
        expect(sheetFinder, findsOneWidget);
        expect(
          Navigator.of(tester.element(sheetFinder)),
          same(rootNavKey.currentState),
        );
        expect(
          Navigator.of(tester.element(sheetFinder)),
          isNot(same(nestedNavKey.currentState)),
        );

        final submitFinder = find.byKey(const ValueKey('feedback-submit-btn'));
        final idleSubmitBottom = tester.getBottomRight(submitFinder).dy;
        // Button sits comfortably above the 34dp home indicator (852 - 34 = 818).
        expect(idleSubmitBottom, lessThanOrEqualTo(852 - 34 - 20));

        // Open soft keyboard (300dp viewInsets) and confirm button rises cleanly & is hittable.
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        tester.view.padding = FakeViewPadding.zero;
        await tester.pumpAndSettle();

        final kbSubmitBottom = tester.getBottomRight(submitFinder).dy;
        expect(kbSubmitBottom, lessThanOrEqualTo(852 - 300));

        await tester.enterText(
          find.byKey(const ValueKey('feedback-message-input')),
          'Bottom sheet sits cleanly above bar and keyboard',
        );
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(submitted, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
