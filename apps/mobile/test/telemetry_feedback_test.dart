import 'dart:io';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/app_ping_service.dart';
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
      expect(captured!['appVersion'], '1.0.0');
      expect(find.text('Thanks! Feedback sent anonymously.'), findsOneWidget);
    });
  });
}
