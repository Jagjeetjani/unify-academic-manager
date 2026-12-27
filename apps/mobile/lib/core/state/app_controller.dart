import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:portal_engine/portal_engine.dart';
import '../services/background_sync_service.dart';
import '../services/debug_capture_service.dart';
import '../services/notification_service.dart';
import '../services/secure_credentials.dart';
import '../services/widget_sync_service.dart';

class AppState {
  const AppState({
    this.isInitialized = false,
    this.isSyncing = false,
    this.syncStage = '',
    this.syncProgress = 0.0,
    this.isUnlocked = true,
    this.errorMessage,
    this.syncWarnings = const [],
    this.debugCaptureEnabled = kDebugMode,
    this.bundle,
    this.snapshot,
    this.preferences = const AppPreferences(),
    this.alerts = const [],
    this.tasks = const [],
    this.readNoticeIds = const {},
    this.savedUid = '',
  });

  final bool isInitialized;
  final bool isSyncing;
  final String syncStage;
  final double syncProgress;
  final bool isUnlocked;
  final String? errorMessage;
  final List<String> syncWarnings;
  final bool debugCaptureEnabled;
  final PortalBundle? bundle;
  final AcademicSnapshot? snapshot;
  final AppPreferences preferences;
  final List<ChangeAlert> alerts;
  final List<PlannerTask> tasks;
  final Set<String> readNoticeIds;
  final String savedUid;

  bool get hasSession => snapshot != null;
  bool get isDemoMode => preferences.portalId == 'cuims_demo';
  int get unreadAlertsCount => alerts.where((a) => !a.isRead).length;
  int get unreadNoticesCount => (snapshot?.notices ?? [])
      .where((n) => !readNoticeIds.contains(n.id))
      .length;
  int get pendingTasksCount => tasks.where((t) => !t.isCompleted).length;

  AppState copyWith({
    bool? isInitialized,
    bool? isSyncing,
    String? syncStage,
    double? syncProgress,
    bool? isUnlocked,
    String? errorMessage,
    bool clearError = false,
    List<String>? syncWarnings,
    bool? debugCaptureEnabled,
    PortalBundle? bundle,
    AcademicSnapshot? snapshot,
    bool clearSnapshot = false,
    AppPreferences? preferences,
    List<ChangeAlert>? alerts,
    List<PlannerTask>? tasks,
    Set<String>? readNoticeIds,
    String? savedUid,
  }) =>
      AppState(
        isInitialized: isInitialized ?? this.isInitialized,
        isSyncing: isSyncing ?? this.isSyncing,
        syncStage: syncStage ?? this.syncStage,
        syncProgress: syncProgress ?? this.syncProgress,
        isUnlocked: isUnlocked ?? this.isUnlocked,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        syncWarnings: syncWarnings ?? this.syncWarnings,
        debugCaptureEnabled: debugCaptureEnabled ?? this.debugCaptureEnabled,
        bundle: bundle ?? this.bundle,
        snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
        preferences: preferences ?? this.preferences,
        alerts: alerts ?? this.alerts,
        tasks: tasks ?? this.tasks,
        readNoticeIds: readNoticeIds ?? this.readNoticeIds,
        savedUid: savedUid ?? this.savedUid,
      );
}

class AppController extends StateNotifier<AppState> {
  AppController({
    AcademicDatabase? database,
    SecureCredentialsStore? credentialsStore,
    PortalRegistry? registry,
  })  : _db = database,
        _creds = credentialsStore ?? SecureCredentialsStore(),
        _registry = registry ?? _defaultRegistry(),
        super(const AppState());

  AcademicDatabase? _db;
  final SecureCredentialsStore _creds;
  final PortalRegistry _registry;
  final DebugCaptureService _debugCapture = DebugCaptureService();
  PortalAdapter? _activeAdapter;
  final Map<String, DateTime> _lastRefreshByScope = {};
  bool _permissionAskedThisRun = false;

  static const Duration kManualRefreshCooldown = Duration(seconds: 60);

  /// Optional Cloudflare Pages Ed25519 public key (Base64) & detached signature URL.
  /// Leave empty until remote bundle hosting + keypair provisioning is live.
  static const String kPinnedBundlePublicKeyBase64 = '';
  static const String kPinnedBundleSignatureUrl = '';

  static PortalRegistry _defaultRegistry() => PortalRegistry()
    ..register('cuims_mohali', (b) => CuimsMohaliAdapter(bundle: b))
    ..register('cuims_demo', (b) => DemoPortalAdapter(bundle: b));

  PortalRegistry get registry => _registry;

  void dismissError() => state = state.copyWith(clearError: true);

  void dismissSyncWarnings() => state = state.copyWith(syncWarnings: const []);

  void setDebugCaptureEnabled(bool enabled) {
    if (!kDebugMode) return;
    state = state.copyWith(debugCaptureEnabled: enabled);
    if (state.preferences.portalId == 'cuims_mohali' && state.bundle != null) {
      _activeAdapter = _createLiveAdapter(state.bundle!);
    }
  }

  PortalAdapter _createAdapter(String portalId, PortalBundle bundle) {
    if (portalId == 'cuims_mohali') return _createLiveAdapter(bundle);
    return _registry.create(portalId, bundle);
  }

  PortalAdapter _createLiveAdapter(PortalBundle bundle) {
    if (kDebugMode && state.debugCaptureEnabled) {
      return CuimsMohaliAdapter(bundle: bundle, debugCapture: _debugCapture);
    }
    return CuimsMohaliAdapter(bundle: bundle);
  }

  bool _checkCooldown(String scope) {
    final last = _lastRefreshByScope[scope];
    if (last == null) return true;
    final elapsed = DateTime.now().difference(last);
    if (elapsed >= kManualRefreshCooldown) return true;
    final waitSecs = (kManualRefreshCooldown - elapsed).inSeconds.clamp(1, 60);
    state = state.copyWith(
      errorMessage: 'Recently synced. Please wait ${waitSecs}s before refreshing again.',
    );
    return false;
  }

  Future<void> _persistCookiesIfLive(PortalAdapter adapter) async {
    if (adapter is CuimsMohaliAdapter) {
      await _creds.saveSessionCookies(adapter.exportCookiesJson());
    }
  }

  Future<void> _hydrateCookiesIfLive(PortalAdapter adapter) async {
    if (adapter is CuimsMohaliAdapter) {
      final raw = await _creds.readSessionCookies();
      adapter.hydrateCookiesJson(raw);
    }
  }

  Future<void> _maybeRequestNotificationPermissionOnce() async {
    if (_permissionAskedThisRun) return;
    _permissionAskedThisRun = true;
    if (state.preferences.classRemindersEnabled && state.hasSession) {
      await NotificationService.instance.requestPermission();
    }
  }

  Future<void> bootstrap() async {
    try {
      final rawBundle = await rootBundle.loadString('assets/cuims_bundle.json');
      var bundle = PortalBundle.fromJsonString(rawBundle);

      if (_db == null) {
        final key = await _creds.getOrCreateDatabaseKey();
        final dir = await getApplicationDocumentsDirectory();
        _db = AcademicDatabase.openFile(
          p.join(dir.path, 'cu_pulse_v1.db'),
          FieldCipher(key),
        );
      }

      final prefs = _db!.loadPreferences();
      if (prefs.remoteBundleUrl.startsWith('https://')) {
        final bundleRes = await RemoteBundleLoader().fetch(
          bundleUrl: prefs.remoteBundleUrl,
          fallback: bundle,
          signatureUrl: kPinnedBundleSignatureUrl.isEmpty
              ? null
              : kPinnedBundleSignatureUrl,
          ed25519PublicKeyBase64: kPinnedBundlePublicKeyBase64.isEmpty
              ? null
              : kPinnedBundlePublicKeyBase64,
          allowedBaseUrlHosts: CuimsMohaliAdapter.pinnedHosts,
        );
        bundle = bundleRes.bundle;
      }

      final savedSnap = await _db!.loadSnapshot(prefs.portalId);
      final savedCreds = await _creds.readCuimsCredentials();
      _activeAdapter = _createAdapter(prefs.portalId, bundle);
      await _hydrateCookiesIfLive(_activeAdapter!);

      await NotificationService.instance.initialize();
      await BackgroundSyncService.initialize();

      final loadedAlerts = await _db!.listAlerts();
      final loadedTasks = await _db!.listTasks();

      state = state.copyWith(
        isInitialized: true,
        isUnlocked: !prefs.biometricLockEnabled || savedSnap == null,
        bundle: bundle,
        snapshot: savedSnap,
        preferences: prefs,
        alerts: loadedAlerts,
        tasks: loadedTasks,
        readNoticeIds: _db!.readNoticeIds(),
        savedUid: savedCreds?.$1 ?? savedSnap?.profile.uid ?? '',
      );

      if (savedSnap != null) {
        unawaited(WidgetSyncService.pushTimetable(savedSnap.timetable));
        unawaited(_maybeRequestNotificationPermissionOnce());
      }
    } catch (e) {
      state = state.copyWith(
        isInitialized: true,
        bundle: PortalBundle.cuimsDefault(),
        errorMessage: 'Startup error: $e',
      );
    }
  }

  /// Instant offline exploration using the realistic CU Mohali Demo Sandbox.
  Future<void> startDemoMode() async {
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final updatedPrefs = state.preferences.copyWith(portalId: 'cuims_demo');
    _db?.savePreferences(updatedPrefs);
    _activeAdapter = _registry.create('cuims_demo', bundle);
    state = state.copyWith(
      preferences: updatedPrefs,
      isSyncing: true,
      syncStage: 'Loading demo...',
      syncProgress: 0.3,
      clearError: true,
      syncWarnings: const [],
    );

    try {
      final res = await _activeAdapter!.fetchFullSnapshot(
        onProgress: (stage, completed, total) {
          state = state.copyWith(
            syncStage: stage,
            syncProgress: total > 0 ? completed / total : 0,
          );
        },
      );
      if (res.isErr) {
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage: res.failureOrNull?.message,
        );
        return;
      }
      final snap = res.dataOrNull!;
      await _db?.saveSnapshot(snap);
      final alerts = await _db?.listAlerts() ?? const [];
      final tasks = await _db?.listTasks() ?? const [];
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        snapshot: snap,
        savedUid: snap.profile.uid,
        alerts: alerts,
        tasks: tasks,
        syncWarnings: const [],
      );
      // Fire-and-forget platform hooks so entering dashboard is instant.
      unawaited(WidgetSyncService.pushTimetable(snap.timetable));
      unawaited(_maybeRequestNotificationPermissionOnce());
      unawaited(
        NotificationService.instance.scheduleNextClassReminders(
          timetable: snap.timetable,
          minutesBefore: updatedPrefs.classReminderMinutes,
          enabled: updatedPrefs.classRemindersEnabled,
        ),
      );
    } catch (e) {
      state = state.copyWith(isSyncing: false, syncStage: '', errorMessage: '$e');
    }
  }

  Future<PortalResult<void>> signInCuims({
    required String uid,
    required String password,
    required CaptchaSolver captchaSolver,
    bool rememberCredentials = true,
  }) async {
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    if (kDebugMode && state.debugCaptureEnabled) {
      await _debugCapture.resetSession();
    }
    final adapter = _createLiveAdapter(bundle);
    _activeAdapter = adapter;
    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Connecting to CUIMS...',
      syncProgress: 0.1,
      clearError: true,
      syncWarnings: const [],
    );

    final loginRes = await adapter.login(
      PortalCredentials(uid: uid, password: password),
      captchaSolver: captchaSolver,
    );
    if (loginRes.isErr) {
      final f = loginRes.failureOrNull!;
      state = state.copyWith(isSyncing: false, syncStage: '', errorMessage: f.message);
      return loginRes;
    }

    await _persistCookiesIfLive(adapter);
    if (rememberCredentials) {
      await _creds.saveCuimsCredentials(uid: uid, password: password);
    }
    final updatedPrefs = state.preferences.copyWith(portalId: 'cuims_mohali');
    _db?.savePreferences(updatedPrefs);
    state = state.copyWith(preferences: updatedPrefs, savedUid: uid.trim());

    await refreshSnapshot(bypassCooldown: true);
    await BackgroundSyncService.schedule(updatedPrefs.backgroundSyncHours);
    unawaited(_maybeRequestNotificationPermissionOnce());
    return const PortalOk(null);
  }

  Future<void> refreshSnapshot({bool bypassCooldown = false}) async {
    if (!bypassCooldown && !_checkCooldown('full')) return;
    _lastRefreshByScope['full'] = DateTime.now();

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);

    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Refreshing academic data...',
      syncProgress: 0.05,
      clearError: true,
      syncWarnings: const [],
    );

    try {
      final res = await adapter.fetchFullSnapshot(
        previousSnapshot: state.snapshot,
        onProgress: (stage, completed, total) {
          state = state.copyWith(
            syncStage: stage,
            syncProgress: total > 0 ? completed / total : 0,
          );
        },
      );
      if (res.isErr) {
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage: res.failureOrNull?.message,
        );
        return;
      }
      await _persistCookiesIfLive(adapter);
      final snap = res.dataOrNull!;
      final newAlerts = await _db?.saveSnapshot(snap) ?? const <ChangeAlert>[];
      final alerts = await _db?.listAlerts() ?? const [];
      state = state.copyWith(
        isSyncing: false,
        snapshot: snap,
        syncStage: '',
        syncProgress: 1.0,
        alerts: alerts,
        syncWarnings: snap.syncWarnings,
      );
      unawaited(WidgetSyncService.pushTimetable(snap.timetable));
      unawaited(
        NotificationService.instance.scheduleNextClassReminders(
          timetable: snap.timetable,
          minutesBefore: state.preferences.classReminderMinutes,
          enabled: state.preferences.classRemindersEnabled,
        ),
      );
      if (newAlerts.isNotEmpty) {
        unawaited(NotificationService.instance.showDeltaAlerts(newAlerts));
      }
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        errorMessage: '$e',
      );
    }
  }

  Future<void> refreshAttendance() => _refreshSection(
        scope: 'attendance',
        label: 'attendance',
        run: (adapter, current) async {
          final res = await adapter.fetchAttendance();
          if (res.isErr) return PortalErr(res.failureOrNull!);
          return PortalOk(current.copyWith(
            attendance: res.dataOrNull!,
            fetchedAt: DateTime.now(),
          ));
        },
      );

  Future<void> refreshTimetable() => _refreshSection(
        scope: 'timetable',
        label: 'timetable',
        run: (adapter, current) async {
          final res = await adapter.fetchTimetable();
          if (res.isErr) return PortalErr(res.failureOrNull!);
          final next = current.copyWith(
            timetable: res.dataOrNull!,
            fetchedAt: DateTime.now(),
          );
          unawaited(WidgetSyncService.pushTimetable(next.timetable));
          unawaited(
            NotificationService.instance.scheduleNextClassReminders(
              timetable: next.timetable,
              minutesBefore: state.preferences.classReminderMinutes,
              enabled: state.preferences.classRemindersEnabled,
            ),
          );
          return PortalOk(next);
        },
      );

  Future<void> refreshMarksAndResults() => _refreshSection(
        scope: 'academics',
        label: 'marks & results',
        run: (adapter, current) async {
          final marksRes = await adapter.fetchMarks();
          final resultsRes = await adapter.fetchResults();
          if (marksRes.isErr && resultsRes.isErr) {
            return PortalErr(marksRes.failureOrNull!);
          }
          final warnings = <String>[
            if (marksRes.isErr) 'Marks kept cached (${marksRes.failureOrNull?.message})',
            if (resultsRes.isErr) 'Results kept cached (${resultsRes.failureOrNull?.message})',
          ];
          return PortalOk(current.copyWith(
            marks: marksRes.dataOrNull ?? current.marks,
            results: resultsRes.dataOrNull ?? current.results,
            fetchedAt: DateTime.now(),
            syncWarnings: warnings,
          ));
        },
      );

  Future<void> _refreshSection({
    required String scope,
    required String label,
    required Future<PortalResult<AcademicSnapshot>> Function(
      PortalAdapter adapter,
      AcademicSnapshot current,
    ) run,
  }) async {
    final current = state.snapshot;
    if (current == null) return refreshSnapshot();
    if (!_checkCooldown(scope)) return;
    _lastRefreshByScope[scope] = DateTime.now();

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);

    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Syncing $label...',
      syncProgress: 0.4,
      clearError: true,
    );
    try {
      final res = await run(adapter, current);
      if (res.isErr) {
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage: res.failureOrNull?.message,
        );
        return;
      }
      await _persistCookiesIfLive(adapter);
      final updated = res.dataOrNull!;
      await _db?.saveSnapshot(updated);
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        syncProgress: 1.0,
        snapshot: updated,
        alerts: await _db?.listAlerts() ?? state.alerts,
        syncWarnings: updated.syncWarnings,
      );
    } catch (e) {
      state = state.copyWith(isSyncing: false, syncStage: '', errorMessage: '$e');
    }
  }

  Future<void> updatePreferences(AppPreferences next) async {
    final prev = state.preferences;
    _db?.savePreferences(next);
    state = state.copyWith(preferences: next);

    if (prev.backgroundSyncHours != next.backgroundSyncHours) {
      await BackgroundSyncService.schedule(next.backgroundSyncHours);
    }
    if (prev.classRemindersEnabled != next.classRemindersEnabled ||
        prev.classReminderMinutes != next.classReminderMinutes) {
      final tt = state.snapshot?.timetable ?? const [];
      await NotificationService.instance.scheduleNextClassReminders(
        timetable: tt,
        minutesBefore: next.classReminderMinutes,
        enabled: next.classRemindersEnabled,
      );
    }
  }

  void toggleHideSubject(String subjectCode) {
    final cur = Set<String>.from(state.preferences.hiddenSubjectCodes);
    if (!cur.remove(subjectCode)) cur.add(subjectCode);
    updatePreferences(state.preferences.copyWith(hiddenSubjectCodes: cur));
  }

  void setUnlocked(bool unlocked) {
    state = state.copyWith(isUnlocked: unlocked);
  }

  Future<void> upsertTask(PlannerTask task) async {
    await _db?.upsertTask(task);
    await NotificationService.instance.scheduleTaskReminder(task);
    state = state.copyWith(tasks: await _db?.listTasks() ?? state.tasks);
  }

  Future<void> deleteTask(String id) async {
    _db?.deleteTask(id);
    await NotificationService.instance.cancelTaskReminder(id);
    state = state.copyWith(tasks: await _db?.listTasks() ?? state.tasks);
  }

  Future<void> markAllAlertsRead() async {
    _db?.markAllAlertsRead();
    state = state.copyWith(alerts: await _db?.listAlerts() ?? const []);
  }

  /// Fetches a live rotating mess meal barcode strictly in memory (never cached/logged).
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode() async {
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);
    return adapter.fetchMessBarcode();
  }

  /// Lazily loads date-wise lecture history for a single subject via `GetFullReport`
  /// and caches it inside the encrypted snapshot.
  Future<void> loadSubjectLectures(String subjectCode) async {
    final current = state.snapshot;
    if (current == null) return;
    final subject = current.attendance
        .where((a) => a.subjectCode == subjectCode)
        .firstOrNull;
    if (subject == null) return;
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);
    try {
      final res = await adapter.fetchSubjectLectures(subject);
      if (res.isErr) {
        if (kDebugMode) {
          debugPrint('[AppController] loadSubjectLectures skipped: ${res.failureOrNull?.message}');
        }
        return;
      }
      final fetched = res.dataOrNull!;
      final merged = [
        ...current.lectures.where((l) => l.subjectCode != subjectCode),
        ...fetched,
      ];
      final updated = current.copyWith(lectures: merged);
      await _db?.saveSnapshot(updated);
      state = state.copyWith(snapshot: updated);
    } catch (e) {
      if (kDebugMode) debugPrint('[AppController] loadSubjectLectures error: $e');
    }
  }

  /// Lazily loads Duty Leave history (~13s CUIMS SSR) only when requested inside LeavesPage.
  Future<void> refreshDutyLeaves() async {
    final current = state.snapshot;
    if (current == null) return;
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);
    if (adapter is! CuimsMohaliAdapter) return;
    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Loading duty leave history...',
      syncProgress: 0.5,
      clearError: true,
    );
    try {
      final res = await adapter.fetchDutyLeaves();
      if (res.isErr) {
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage: res.failureOrNull?.message,
        );
        return;
      }
      final merged = [
        ...current.leaves.where((l) => l.type != 'Duty Leave'),
        ...res.dataOrNull!,
      ];
      final updated = current.copyWith(leaves: merged);
      await _db?.saveSnapshot(updated);
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        syncProgress: 1.0,
        snapshot: updated,
      );
    } catch (e) {
      state = state.copyWith(isSyncing: false, syncStage: '', errorMessage: '$e');
    }
  }

  void markNoticeRead(String noticeId) {
    _db?.markNoticeRead(noticeId);
    state = state.copyWith(readNoticeIds: _db?.readNoticeIds() ?? const {});
  }

  Future<RemoteBundleFetchResult> refreshRemoteBundle(String url) async {
    final fallback = state.bundle ?? PortalBundle.cuimsDefault();
    final result = await RemoteBundleLoader().fetch(
      bundleUrl: url,
      fallback: fallback,
      signatureUrl:
          kPinnedBundleSignatureUrl.isEmpty ? null : kPinnedBundleSignatureUrl,
      ed25519PublicKeyBase64: kPinnedBundlePublicKeyBase64.isEmpty
          ? null
          : kPinnedBundlePublicKeyBase64,
      allowedBaseUrlHosts: CuimsMohaliAdapter.pinnedHosts,
    );
    if (!result.usedFallback) {
      state = state.copyWith(bundle: result.bundle);
      await updatePreferences(
        state.preferences.copyWith(remoteBundleUrl: url.trim()),
      );
    }
    return result;
  }

  Future<String> exportEncryptedBackup(String passphrase) async {
    if (_db == null) throw StateError('Database not initialized.');
    return _db!.exportEncryptedBackup(
      passphrase: passphrase,
      portalId: state.preferences.portalId,
    );
  }

  Future<void> importEncryptedBackup(String envelope, String passphrase) async {
    if (_db == null) throw StateError('Database not initialized.');
    await _db!.importEncryptedBackup(
      backupEnvelope: envelope,
      passphrase: passphrase,
    );
    final prefs = _db!.loadPreferences();
    final restoredSnap = await _db!.loadSnapshot(prefs.portalId);
    _activeAdapter = _createAdapter(prefs.portalId, state.bundle ?? PortalBundle.cuimsDefault());
    state = state.copyWith(
      preferences: prefs,
      snapshot: restoredSnap,
      tasks: await _db!.listTasks(),
      alerts: await _db!.listAlerts(),
      readNoticeIds: _db!.readNoticeIds(),
      savedUid: restoredSnap?.profile.uid ?? state.savedUid,
      clearError: true,
    );
  }

  Future<void> signOut({bool wipeLocalData = false}) async {
    await _activeAdapter?.logout();
    await _creds.clearCuimsCredentials();
    await _creds.clearSessionCookies();
    _lastRefreshByScope.clear();
    if (wipeLocalData) {
      _db?.wipeAll();
    } else {
      // Always clear account-scoped snapshots, alerts, and notice read states
      // so the next student signing in never sees the previous student's data.
      _db?.clearAccountData();
    }
    state = state.copyWith(
      clearSnapshot: true,
      clearError: true,
      syncWarnings: const [],
      isUnlocked: true,
      preferences: wipeLocalData ? const AppPreferences() : state.preferences,
      alerts: const [],
      readNoticeIds: const {},
      tasks: wipeLocalData ? const [] : state.tasks,
      savedUid: '',
    );
  }

  @override
  void dispose() {
    _db?.close();
    super.dispose();
  }
}

final appControllerProvider = StateNotifierProvider<AppController, AppState>(
  (ref) => AppController(),
);
