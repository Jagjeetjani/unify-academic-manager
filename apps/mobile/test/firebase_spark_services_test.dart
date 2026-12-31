import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/fcm_topic_service.dart';
import 'package:cu_pulse/core/services/firebase_bootstrap.dart';
import 'package:cu_pulse/core/services/remote_config_service.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/dashboard/dashboard_page.dart';
import 'package:cu_pulse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

class _TestBannerController extends AppController {
  _TestBannerController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  void runPostBootTasks() {}

  @override
  Future<void> refreshRemoteConfig({bool force = false}) async {}

  @override
  Future<void> refreshMessMenu({bool forceRefresh = false}) async {}

  @override
  Future<void> refreshCampusContacts({bool forceRefresh = false}) async {}

  @override
  Future<void> dismissHomeBanner(String bannerId) async {
    state = state.copyWith(
      dismissedBannerIds: {...state.dismissedBannerIds, bannerId.trim()},
    );
  }
}

void main() {
  group('FirebaseBootstrap & CrashReporter safety', () {
    test('degrades safely to no-op when Firebase is unavailable', () async {
      FirebaseBootstrap.setAvailableForTest(false);
      expect(FirebaseBootstrap.isAvailable, isFalse);

      // Must complete with zero exceptions even with unexpected metadata keys.
      await CrashReporter.recordNonFatal(
        StateError('parser boom'),
        StackTrace.current,
        contextTag: 'test_stage',
        safeMeta: {
          'portal_screen': 'attendance',
          'parser_stage': 'rows',
          'uid': 'MUST_BE_STRIPPED',
          'cookie': 'MUST_BE_STRIPPED',
        },
      );

      final filtered = CrashReporter.sanitizeMeta({
        'app_version': '1.0.0',
        'stay_mode': 'boys',
        'portal_screen': 'marks',
        'parser_stage': 'table',
        'uid': 'secret',
        'password': 'secret',
        'raw_html': '<html>...</html>',
      });
      expect(
        filtered.keys,
        unorderedEquals([
          'app_version',
          'stay_mode',
          'portal_screen',
          'parser_stage',
        ]),
      );
      expect(filtered.containsKey('uid'), isFalse);
      expect(filtered.containsKey('password'), isFalse);
      expect(filtered.containsKey('raw_html'), isFalse);
    });
  });

  group('RemoteConfigDataResolver fallback chain', () {
    const validMessRc = '''
    {"version":1,"days":{"monday":{"breakfast":"Poha, Tea"}}}
    ''';
    const validMessBundled = '''
    {"version":1,"days":{"monday":{"breakfast":"Aloo Paratha, Curd"}}}
    ''';
    const validContactsRc = '''
    {"schemaVersion":1,"lastVerified":"2026-12","helplineIvr":[],"infoDesks":[],"contacts":[{"id":"c1","title":"RC SOS","category":"emergency","phones":["100"]}]}
    ''';
    const validContactsBundled = '''
    {"schemaVersion":1,"lastVerified":"2026-12","helplineIvr":[],"infoDesks":[],"contacts":[{"id":"c2","title":"Bundled SOS","category":"emergency","phones":["101"]}]}
    ''';

    test('valid Remote Config overrides cached and bundled mess menu', () {
      final res = RemoteConfigDataResolver.resolveMessMenu(
        remoteConfigRaw: validMessRc,
        cachedJson: const {
          'version': 1,
          'days': {
            'monday': {'breakfast': 'Cached Idli'},
          },
        },
        bundledAssetRaw: validMessBundled,
      );
      expect(res, isNotNull);
      expect(res!.source, 'remote_config');
      expect(res.menu.dayForKey('monday')?.breakfast.singleLineSummary, 'Poha, Tea');
    });

    test('malformed Remote Config falls back cleanly to cache then bundled asset', () {
      final fromCache = RemoteConfigDataResolver.resolveMessMenu(
        remoteConfigRaw: '{not-valid-json',
        cachedJson: const {
          'version': 1,
          'days': {
            'monday': {'breakfast': 'Cached Idli'},
          },
        },
        bundledAssetRaw: validMessBundled,
      );
      expect(fromCache?.source, 'cache');
      expect(
        fromCache?.menu.dayForKey('monday')?.breakfast.singleLineSummary,
        'Cached Idli',
      );

      final fromBundled = RemoteConfigDataResolver.resolveMessMenu(
        remoteConfigRaw: '',
        cachedJson: null,
        bundledAssetRaw: validMessBundled,
      );
      expect(fromBundled?.source, 'bundled');
      expect(
        fromBundled?.menu.dayForKey('monday')?.breakfast.singleLineSummary,
        'Aloo Paratha, Curd',
      );
    });

    test('contacts resolver honors Remote Config -> cache -> bundled chain', () {
      final rc = RemoteConfigDataResolver.resolveCampusContacts(
        remoteConfigRaw: validContactsRc,
        bundledAssetRaw: validContactsBundled,
      );
      expect(rc?.source, 'remote_config');
      expect(rc?.directory.contacts.first.title, 'RC SOS');

      final bundled = RemoteConfigDataResolver.resolveCampusContacts(
        remoteConfigRaw: '{"schemaVersion":0,"contacts":[]}',
        bundledAssetRaw: validContactsBundled,
      );
      expect(bundled?.source, 'bundled');
      expect(bundled?.directory.contacts.first.title, 'Bundled SOS');
    });
  });

  group('HomeBannerConfig & AppUpdateConfig', () {
    test('parses banner config and skips inactive/malformed payloads', () {
      expect(HomeBannerConfig.tryParse('').isActive, isFalse);
      expect(
        HomeBannerConfig.tryParse('{"id":"","title":"Hi"}').isActive,
        isFalse,
      );
      final active = HomeBannerConfig.tryParse(
        '{"id":"b-1","title":"Library Extended","body":"Open till 11 PM","route":"/notices","tone":"warning","dismissible":true}',
      );
      expect(active.isActive, isTrue);
      expect(active.id, 'b-1');
      expect(active.tone, 'warning');
      expect(active.route, '/notices');
    });

    test('compares semver accurately for optional and force updates', () {
      expect(AppUpdateConfig.compareSemver('1.0.0', '1.0.0'), 0);
      expect(AppUpdateConfig.compareSemver('1.0.1', '1.0.0'), 1);
      expect(AppUpdateConfig.compareSemver('1.2.0', '1.10.0'), -1);
      expect(AppUpdateConfig.compareSemver('v2.0.0', '1.9.9+1'), 1);

      final optional = AppUpdateConfig.tryParse(
        '{"latestVersion":"1.1.0","minSupportedVersion":"1.0.0","updateUrl":"https://example.com/app","notes":"Bug fixes"}',
      );
      expect(optional.hasOptionalUpdate(currentVersion: '1.0.0'), isTrue);
      expect(optional.requiresForceUpdate(currentVersion: '1.0.0'), isFalse);

      final forced = AppUpdateConfig.tryParse(
        '{"latestVersion":"2.0.0","minSupportedVersion":"1.5.0","updateUrl":"https://example.com/app"}',
      );
      expect(forced.hasOptionalUpdate(currentVersion: '1.0.0'), isTrue);
      expect(forced.requiresForceUpdate(currentVersion: '1.0.0'), isTrue);
    });
  });

  group('FcmTopicService', () {
    test('maps stay modes to mutually exclusive topics and diffs cleanly', () {
      expect(
        FcmTopicService.stayModeTopic(const AppPreferences(stayMode: 'boys')),
        FcmTopicService.topicHostelBoys,
      );
      expect(
        FcmTopicService.stayModeTopic(const AppPreferences(stayMode: 'girls')),
        FcmTopicService.topicHostelGirls,
      );
      expect(
        FcmTopicService.stayModeTopic(
          const AppPreferences(stayMode: 'dayScholar'),
        ),
        FcmTopicService.topicDayScholars,
      );

      final diff = FcmTopicService.computeTopicDiff(
        previousStayTopic: FcmTopicService.topicHostelBoys,
        nextStayTopic: FcmTopicService.topicDayScholars,
      );
      expect(diff.unsubscribe, [FcmTopicService.topicHostelBoys]);
      expect(diff.subscribe, [FcmTopicService.topicDayScholars]);

      final noop = FcmTopicService.computeTopicDiff(
        previousStayTopic: FcmTopicService.topicHostelGirls,
        nextStayTopic: FcmTopicService.topicHostelGirls,
      );
      expect(noop.unsubscribe, isEmpty);
      expect(noop.subscribe, isEmpty);
    });

    test('validates push deep-link routes against allowlist', () {
      expect(FcmTopicService.resolveAllowedRoute({'route': '/notices'}), '/notices');
      expect(FcmTopicService.resolveAllowedRoute({'route': '/datesheet'}), '/datesheet');
      expect(FcmTopicService.resolveAllowedRoute({'route': '/contacts'}), '/contacts');
      expect(FcmTopicService.resolveAllowedRoute({'route': '/academics'}), '/academics');
      expect(FcmTopicService.resolveAllowedRoute({'route': '/evil-path'}), isNull);
    });
  });

  testWidgets('Home displays dismissible Remote Config banner and optional Update card', (tester) async {
    final ctrl = _TestBannerController(
      AppState(
        isInitialized: true,
        snapshot: AcademicSnapshot(
          portalId: 'cuims_mohali',
          fetchedAt: DateTime(2026, 12, 30, 12, 0),
          profile: const StudentProfile(uid: '23BCS00001', name: 'Sample User'),
        ),
        homeBanner: const HomeBannerConfig(
          id: 'banner-1',
          title: 'Campus Advisory',
          body: 'Library remains open till midnight this week.',
          route: '/notices',
          tone: 'info',
          dismissible: true,
        ),
        appUpdate: const AppUpdateConfig(
          latestVersion: '1.1.0',
          minSupportedVersion: '1.0.0',
          updateUrl: 'https://example.com/unify',
          notes: 'Faster sync and UI polish.',
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: MaterialApp(
          theme: CuTheme.dark(),
          builder: (_, child) => MediaQuery(
            data: const MediaQueryData(
              size: Size(393, 852),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: DashboardPage(nowOverride: DateTime(2026, 12, 30, 12, 0)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Update Available'), findsOneWidget);
    expect(find.text('Campus Advisory'), findsOneWidget);

    await tester.tap(find.byTooltip('Dismiss banner'));
    await tester.pumpAndSettle();
    expect(find.text('Campus Advisory'), findsNothing);
    expect(find.text('Update Available'), findsOneWidget);
  });

  testWidgets('MainShell renders zero top error/warning banners and keeps Home header offset fixed', (tester) async {
    final baseSnap = AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2026, 12, 31, 10, 0),
      profile: const StudentProfile(uid: '23BCS00001', name: 'Sample User'),
    );

    final cleanCtrl = _TestBannerController(
      AppState(isInitialized: true, snapshot: baseSnap),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('shell-clean'),
        overrides: [appControllerProvider.overrideWith((_) => cleanCtrl)],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    final baselineTopY = tester.getTopLeft(find.text('Home').first).dy;

    final warnCtrl = _TestBannerController(
      AppState(
        isInitialized: true,
        snapshot: baseSnap,
        errorMessage: 'CUIMS returned an error page',
        syncWarnings: const [
          'Timetable kept cached (CUIMS returned an error page)',
          'Marks kept cached (timeout)',
        ],
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('shell-warn'),
        overrides: [appControllerProvider.overrideWith((_) => warnCtrl)],
        child: const CuPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    expect(find.textContaining('kept cached'), findsNothing);
    expect(find.textContaining('error page'), findsNothing);
    final warnedTopY = tester.getTopLeft(find.text('Home').first).dy;
    expect(warnedTopY, equals(baselineTopY));
  });

  test('onConfigUpdated snapshot updates Home Banner and Mess Menu live without CUIMS sync', () {
    var refreshSnapshotCalls = 0;
    final ctrl = _RealtimeTrackingController(
      AppState(
        isInitialized: true,
        snapshot: AcademicSnapshot(
          portalId: 'cuims_mohali',
          fetchedAt: DateTime(2026, 12, 31, 10, 0),
          profile: const StudentProfile(uid: '23BCS00001', name: 'Sample User'),
        ),
      ),
      onRefreshSnapshot: () => refreshSnapshotCalls++,
    );
    ctrl.attachRemoteConfigListenerForTest();

    RemoteConfigService.instance.emitRealtimeSnapshotForTest(
      const RemoteConfigSnapshot(
        messMenuJson:
            '{"version":1,"days":{"thursday":{"lunch":"Chole Kulche, Lassi"}}}',
        banner: HomeBannerConfig(
          id: 'live-b-1',
          title: 'Live Advisory',
          body: 'Updated instantly via Remote Config.',
          route: '/notices',
          tone: 'warning',
          dismissible: true,
        ),
      ),
    );

    expect(ctrl.state.homeBanner?.id, 'live-b-1');
    expect(ctrl.state.homeBanner?.title, 'Live Advisory');
    expect(
      ctrl.state.messMenu?.dayForKey('thursday')?.lunch.singleLineSummary,
      'Chole Kulche, Lassi',
    );
    expect(refreshSnapshotCalls, 0);
    expect(ctrl.state.isSyncing, isFalse);

    RemoteConfigService.instance.setUpdateListener(null);
    ctrl.dispose();
  });
}

class _RealtimeTrackingController extends AppController {
  _RealtimeTrackingController(AppState initial, {required this.onRefreshSnapshot}) {
    state = initial;
  }

  final VoidCallback onRefreshSnapshot;

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  void runPostBootTasks() {}

  @override
  Future<void> refreshSnapshot({
    bool bypassCooldown = false,
    bool silent = false,
    double progressBase = 0.0,
    double progressSpan = 1.0,
  }) async {
    onRefreshSnapshot();
  }
}
