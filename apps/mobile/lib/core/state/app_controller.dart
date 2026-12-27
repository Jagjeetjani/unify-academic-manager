import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:portal_engine/portal_engine.dart';
import '../services/background_sync_service.dart';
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
  PortalAdapter? _activeAdapter;

  /// Optional Cloudflare Pages Ed25519 public key (Base64) & detached signature URL.
  /// Leave empty until remote bundle hosting + keypair provisioning is live.
  static const String kPinnedBundlePublicKeyBase64 = '';
  static const String kPinnedBundleSignatureUrl = '';

  static PortalRegistry _defaultRegistry() => PortalRegistry()
    ..register('cuims_mohali', (b) => CuimsMohaliAdapter(bundle: b))
    ..register('cuims_demo', (b) => DemoPortalAdapter(bundle: b));

  PortalRegistry get registry => _registry;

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
      _activeAdapter = _registry.create(prefs.portalId, bundle);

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
    );

    try {
      final res = await _activeAdapter!.fetchFullSnapshot(
        onProgress: (stage, prog) {
          state = state.copyWith(syncStage: stage, syncProgress: prog);
        },
      );
      if (res.isErr) {
        state = state.copyWith(
          isSyncing: false,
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
        snapshot: snap,
        savedUid: snap.profile.uid,
        alerts: alerts,
        tasks: tasks,
      );
      // Fire-and-forget platform hooks so entering dashboard is instant.
      unawaited(WidgetSyncService.pushTimetable(snap.timetable));
      unawaited(
        NotificationService.instance.scheduleNextClassReminders(
          timetable: snap.timetable,
          minutesBefore: updatedPrefs.classReminderMinutes,
          enabled: updatedPrefs.classRemindersEnabled,
        ),
      );
    } catch (e) {
      state = state.copyWith(isSyncing: false, errorMessage: '$e');
    }
  }

  Future<PortalResult<void>> signInCuims({
    required String uid,
    required String password,
    required CaptchaSolver captchaSolver,
    bool rememberCredentials = true,
  }) async {
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter = _registry.create('cuims_mohali', bundle);
    _activeAdapter = adapter;
    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Connecting to CUIMS...',
      syncProgress: 0.1,
      clearError: true,
    );

    final loginRes = await adapter.login(
      PortalCredentials(uid: uid, password: password),
      captchaSolver: captchaSolver,
    );
    if (loginRes.isErr) {
      final f = loginRes.failureOrNull!;
      state = state.copyWith(isSyncing: false, errorMessage: f.message);
      return loginRes;
    }

    if (rememberCredentials) {
      await _creds.saveCuimsCredentials(uid: uid, password: password);
    }
    final updatedPrefs = state.preferences.copyWith(portalId: 'cuims_mohali');
    _db?.savePreferences(updatedPrefs);
    state = state.copyWith(preferences: updatedPrefs, savedUid: uid.trim());

    await refreshSnapshot();
    await BackgroundSyncService.schedule(updatedPrefs.backgroundSyncHours);
    return const PortalOk(null);
  }

  Future<void> refreshSnapshot() async {
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter = _activeAdapter ?? _registry.create(state.preferences.portalId, bundle);
    _activeAdapter = adapter;

    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Refreshing academic data...',
      syncProgress: 0.1,
      clearError: true,
    );

    try {
      final res = await adapter.fetchFullSnapshot(
        onProgress: (stage, prog) {
          state = state.copyWith(syncStage: stage, syncProgress: prog);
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
      final newAlerts = await _db?.saveSnapshot(snap) ?? const <ChangeAlert>[];
      final alerts = await _db?.listAlerts() ?? const [];
      state = state.copyWith(
        isSyncing: false,
        snapshot: snap,
        syncStage: '',
        syncProgress: 1.0,
        alerts: alerts,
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
    state = state.copyWith(tasks: await _db?.listTasks() ?? state.tasks);
  }

  Future<void> markAllAlertsRead() async {
    _db?.markAllAlertsRead();
    state = state.copyWith(alerts: await _db?.listAlerts() ?? const []);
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
    state = state.copyWith(
      preferences: prefs,
      tasks: await _db!.listTasks(),
      alerts: await _db!.listAlerts(),
    );
  }

  Future<void> signOut({bool wipeLocalData = false}) async {
    await _activeAdapter?.logout();
    await _creds.clearCuimsCredentials();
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
