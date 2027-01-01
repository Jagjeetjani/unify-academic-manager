import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:portal_engine/portal_engine.dart';
import '../services/academic_calendar_engine.dart';
import '../services/academic_calendar_service.dart';
import '../services/app_ping_service.dart';
import '../services/background_sync_service.dart';
import '../services/cuims_webview_transport.dart';
import '../services/debug_capture_service.dart';
import '../services/duo_engine.dart';
import '../services/duo_service.dart';
import '../services/fcm_topic_service.dart';
import '../services/firebase_bootstrap.dart';
import '../services/lecture_plan_cache.dart';
import '../services/notification_service.dart';
import '../services/remote_config_service.dart';
import '../services/secure_credentials.dart';
import '../services/session_results_cache.dart';
import '../services/smart_alert_engine.dart';
import '../services/widget_sync_service.dart';
import '../../features/contacts/campus_contacts_models.dart';
import '../../features/contacts/campus_contacts_service.dart';
import '../../features/dashboard/sync_diff_engine.dart';
import '../../features/mess/mess_menu_models.dart';
import '../../features/mess/mess_menu_service.dart';

class AppState {
  const AppState({
    this.isInitialized = false,
    this.isSyncing = false,
    this.isFirstLoginSync = false,
    this.firstLoginDataReady = false,
    this.isProbeRunning = false,
    this.syncStage = '',
    this.syncProgress = 0.0,
    this.activeSections = const {},
    this.sectionCompletedSeq = const {},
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
    this.messMenu,
    this.campusContacts,
    this.academicCalendar,
    this.duoState = const DuoLinkState(),
    this.duoBusy = false,
    this.duoError,
    this.importantMessages = const [],
    this.homeBanner,
    this.appUpdate,
    this.featureFlags,
    this.dismissedBannerIds = const {},
    this.sessionResults = const [],
    this.isScanningAllSessions = false,
    this.sessionScanProgress = '',
  });

  final bool isInitialized;
  final bool isSyncing;
  /// Stays `true` across any route/widget rebuild during initial CUIMS sign-in
  /// and all 4 Phase-1 stages until Home is ready.
  final bool isFirstLoginSync;
  /// True once CUIMS Phase-1 finishes while interactive setup cards are open.
  final bool firstLoginDataReady;
  final bool isProbeRunning;
  final String syncStage;
  final double syncProgress;
  /// Sections currently fetching OR queued for background sync (for spinning UI).
  final Set<String> activeSections;
  /// Monotonic counter incremented when a section completes fresh (for checkmarks).
  final Map<String, int> sectionCompletedSeq;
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
  final WeeklyMessMenu? messMenu;
  final CampusContactsDirectory? campusContacts;
  final AcademicCalendar? academicCalendar;
  final DuoLinkState duoState;
  final bool duoBusy;
  final String? duoError;
  /// Persisted CUIMS dashboard `Important Message` strings (zero SQLite migration).
  final List<String> importantMessages;
  final HomeBannerConfig? homeBanner;
  final AppUpdateConfig? appUpdate;
  final FeatureFlagsConfig? featureFlags;
  final Set<String> dismissedBannerIds;
  final List<SessionResultEntry> sessionResults;
  final bool isScanningAllSessions;
  final String sessionScanProgress;

  /// Combined deduplicated `Important Message` list from persisted store and
  /// `snapshot.notices` entries categorized as `'Important'`.
  List<String> get resolvedImportantMessages {
    final out = <String>[];
    final seen = <String>{};
    for (final raw in importantMessages) {
      final clean = raw.trim();
      if (clean.isNotEmpty && seen.add(clean)) out.add(clean);
    }
    for (final n in snapshot?.notices ?? const <NoticeItem>[]) {
      if (n.category.toLowerCase() != 'important') continue;
      final clean = (n.body.trim().isNotEmpty ? n.body : n.title).trim();
      if (clean.isNotEmpty && seen.add(clean)) out.add(clean);
    }
    return out;
  }

  bool isSectionBusy(String section) => activeSections.contains(section);
  int completedSeqFor(String section) => sectionCompletedSeq[section] ?? 0;

  bool get hasSession => snapshot != null;
  int get unreadAlertsCount => alerts.where((a) => !a.isRead).length;
  int get unreadNoticesCount => (snapshot?.notices ?? [])
      .where((n) => !readNoticeIds.contains(n.id))
      .length;
  int get pendingTasksCount => tasks.where((t) => !t.isCompleted).length;

  AppState copyWith({
    bool? isInitialized,
    bool? isSyncing,
    bool? isFirstLoginSync,
    bool? firstLoginDataReady,
    bool? isProbeRunning,
    String? syncStage,
    double? syncProgress,
    Set<String>? activeSections,
    Map<String, int>? sectionCompletedSeq,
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
    WeeklyMessMenu? messMenu,
    bool clearMessMenu = false,
    CampusContactsDirectory? campusContacts,
    bool clearCampusContacts = false,
    AcademicCalendar? academicCalendar,
    bool clearAcademicCalendar = false,
    DuoLinkState? duoState,
    bool? duoBusy,
    String? duoError,
    bool clearDuoError = false,
    List<String>? importantMessages,
    HomeBannerConfig? homeBanner,
    AppUpdateConfig? appUpdate,
    FeatureFlagsConfig? featureFlags,
    Set<String>? dismissedBannerIds,
    List<SessionResultEntry>? sessionResults,
    bool? isScanningAllSessions,
    String? sessionScanProgress,
  }) =>
      AppState(
        isInitialized: isInitialized ?? this.isInitialized,
        isSyncing: isSyncing ?? this.isSyncing,
        isFirstLoginSync: isFirstLoginSync ?? this.isFirstLoginSync,
        firstLoginDataReady: firstLoginDataReady ?? this.firstLoginDataReady,
        isProbeRunning: isProbeRunning ?? this.isProbeRunning,
        syncStage: syncStage ?? this.syncStage,
        syncProgress: syncProgress ?? this.syncProgress,
        activeSections: activeSections ?? this.activeSections,
        sectionCompletedSeq: sectionCompletedSeq ?? this.sectionCompletedSeq,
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
        messMenu: clearMessMenu ? null : (messMenu ?? this.messMenu),
        campusContacts: clearCampusContacts
            ? null
            : (campusContacts ?? this.campusContacts),
        academicCalendar: clearAcademicCalendar
            ? null
            : (academicCalendar ?? this.academicCalendar),
        duoState: duoState ?? this.duoState,
        duoBusy: duoBusy ?? this.duoBusy,
        duoError: clearDuoError ? null : (duoError ?? this.duoError),
        importantMessages: importantMessages ?? this.importantMessages,
        homeBanner: homeBanner ?? this.homeBanner,
        appUpdate: appUpdate ?? this.appUpdate,
        featureFlags: featureFlags ?? this.featureFlags,
        dismissedBannerIds: dismissedBannerIds ?? this.dismissedBannerIds,
        sessionResults: sessionResults ?? this.sessionResults,
        isScanningAllSessions:
            isScanningAllSessions ?? this.isScanningAllSessions,
        sessionScanProgress: sessionScanProgress ?? this.sessionScanProgress,
      );
}

class AppController extends StateNotifier<AppState> {
  AppController({
    AcademicDatabase? database,
    SecureCredentialsStore? credentialsStore,
    PortalRegistry? registry,
    DuoService? duoService,
    SessionResultsCache? sessionResultsCache,
  })  : _db = database,
        _creds = credentialsStore ?? SecureCredentialsStore(),
        _registry = registry ?? _defaultRegistry(),
        _duoService = duoService ?? DuoService(),
        _sessionResultsCache = sessionResultsCache ?? SessionResultsCache(),
        super(const AppState());

  AcademicDatabase? _db;
  final SecureCredentialsStore _creds;
  final PortalRegistry _registry;
  final DuoService _duoService;
  final SessionResultsCache _sessionResultsCache;
  final DebugCaptureService _debugCapture = DebugCaptureService();
  final CuimsBrowserTransport? _browserTransport =
      (!kIsWeb && (Platform.isAndroid || Platform.isIOS))
          ? CuimsWebViewTransport()
          : null;
  PortalAdapter? _activeAdapter;
  final Map<String, DateTime> _lastRefreshByScope = {};
  final Map<String, DateTime> _sectionLastSyncedAt = {};
  final Set<String> _loadingSections = {};
  final List<String> _bgQueue = [];
  bool _bgQueueRunning = false;
  bool _bgQueueCancelled = false;
  DateTime? _lastBgFetchAt;
  File? _syncTimestampsFile;
  File? _importantMessagesFile;
  File? _academicCalendarFile;
  final MessMenuService _messMenuService = const MessMenuService();
  final CampusContactsService _campusContactsService =
      const CampusContactsService();
  final AcademicCalendarService _academicCalendarService =
      const AcademicCalendarService();
  bool _permissionAskedThisRun = false;
  StreamSubscription<DuoRemoteDoc?>? _duoWatchSub;
  String? _duoWatchedId;
  String? _lastNotifiedPingId;
  bool _reloginInProgress = false;
  bool _reloginInvalidCredentialsLatched = false;
  int _consecutiveReloginFailures = 0;
  DateTime? _reloginBlockedUntil;
  bool _firstLoginUserDone = false;
  Completer<void>? _firstLoginEnterCompleter;

  static const Duration kReloginCooldown = Duration(minutes: 10);
  static const int kMaxConsecutiveReloginFailures = 2;

  /// True when silent auto-relogin is paused due to invalid credentials or
  /// consecutive failures until explicit user sign-in or cooldown expiry.
  bool get isReloginBlocked {
    if (_reloginInvalidCredentialsLatched) return true;
    final until = _reloginBlockedUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void _resetReloginLatch() {
    _reloginInvalidCredentialsLatched = false;
    _consecutiveReloginFailures = 0;
    _reloginBlockedUntil = null;
  }

  void _recordReloginFailure(PortalErrorCode? code) {
    if (code == PortalErrorCode.invalidCredentials) {
      _reloginInvalidCredentialsLatched = true;
      _reloginBlockedUntil = null;
      return;
    }
    _consecutiveReloginFailures++;
    if (_consecutiveReloginFailures >= kMaxConsecutiveReloginFailures) {
      _reloginBlockedUntil = DateTime.now().add(kReloginCooldown);
    }
  }

  /// Evaluates whether [candidate] belongs to the same student account as [incomingUid].
  static bool isSameStudentUid(AcademicSnapshot? candidate, String incomingUid) {
    if (candidate == null) return false;
    final prev = candidate.profile.uid.trim().toUpperCase();
    final next = incomingUid.trim().toUpperCase();
    if (prev.isEmpty || next.isEmpty) return false;
    return prev == next;
  }

  /// Centralizes home-widget + local reminder rescheduling across boot and sync paths.
  void _syncRemindersAndWidget(
    AcademicSnapshot snap, {
    AppPreferences? prefsOverride,
    bool pushWidget = true,
  }) {
    final prefs = prefsOverride ?? state.preferences;
    if (pushWidget) {
      unawaited(
        WidgetSyncService.syncSnapshot(
          snapshot: snap,
          prefs: prefs,
          messMenu: state.messMenu,
          academicCalendar: state.academicCalendar,
          importantMessages: state.resolvedImportantMessages,
          duoState: state.duoState,
        ),
      );
    }
    unawaited(
      NotificationService.instance.syncAllReminders(
        timetable: snap.timetable,
        dateSheet: snap.dateSheet,
        importantMessages: state.resolvedImportantMessages,
        minutesBefore: prefs.classReminderMinutes,
        enabled: prefs.classRemindersEnabled,
        examRemindersEnabled: prefs.examRemindersEnabled,
      ),
    );
  }

  bool _widgetPrefsChanged(AppPreferences prev, AppPreferences next) =>
      prev.stayMode != next.stayMode ||
      prev.isDayScholar != next.isDayScholar ||
      prev.targetAttendance != next.targetAttendance ||
      prev.use24HourTime != next.use24HourTime ||
      prev.hideCgpa != next.hideCgpa ||
      !setEquals(prev.hiddenSubjectCodes, next.hiddenSubjectCodes) ||
      !mapEquals(prev.subjectGoals, next.subjectGoals);

  /// Evaluates strictly deduplicated smart diff alerts and persists updated
  /// alert-crossing / notice-ID / due-balance baselines into [AppPreferences].
  AppPreferences _evaluateAndDispatchSmartAlerts({
    required AcademicSnapshot? previous,
    required AcademicSnapshot next,
    required AppPreferences prefs,
  }) {
    final result = SmartAlertEngine.evaluate(
      previous: previous,
      next: next,
      prefs: prefs,
    );
    _db?.savePreferences(result.updatedPrefs);
    if (result.alerts.isNotEmpty) {
      unawaited(NotificationService.instance.showSmartAlerts(result.alerts));
    }
    return result.updatedPrefs;
  }

  /// Called when the user finishes all 4 interactive setup cards, taps `Skip`,
  /// or taps `Enter Unify ->`. Releases the smart handoff straight into Home.
  void completeFirstLoginSetup() {
    _firstLoginUserDone = true;
    final c = _firstLoginEnterCompleter;
    if (c != null && !c.isCompleted) {
      c.complete();
    }
  }

  static const Duration kManualRefreshCooldown = Duration(seconds: 60);
  static const Duration kRemoteConfigResumeThrottle = Duration(seconds: 60);
  DateTime? _lastRcResumeFetchAt;
  static const Duration kBackgroundQueueSpacing = Duration(milliseconds: 4500);
  static const Duration kDailySectionTtl = Duration(hours: 24);
  /// Tier 1: High-change sections silently refreshed on every app start.
  static const List<String> _kTier1Sections = [
    'attendance',
    'marks',
    'notices',
  ];
  /// Tier 2: Slower-changing sections silently refreshed once every 24 hours.
  static const List<String> _kTier2Sections = [
    'timetable',
    'results',
    'fees',
    'dateSheet',
    'leaves',
    'moocs',
  ];
  static const List<String> _kBackgroundQueueOrder = [
    'marks',
    'results',
    'fees',
    'dateSheet',
    'notices',
    'leaves',
    'moocs',
  ];

  /// Optional Cloudflare Pages Ed25519 public key (Base64) & detached signature URL.
  /// Leave empty until remote bundle hosting + keypair provisioning is live.
  static const String kPinnedBundlePublicKeyBase64 = '';
  static const String kPinnedBundleSignatureUrl = '';

  static PortalRegistry _defaultRegistry() => PortalRegistry()
    ..register('cuims_mohali', (b) => CuimsMohaliAdapter(bundle: b));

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
      return CuimsMohaliAdapter(
        bundle: bundle,
        browserTransport: _browserTransport,
        debugCapture: _debugCapture,
      );
    }
    return CuimsMohaliAdapter(
      bundle: bundle,
      browserTransport: _browserTransport,
    );
  }

  static bool _isRateLimitMessage(String? message) {
    if (message == null || message.isEmpty) return false;
    final low = message.toLowerCase();
    return low.contains('wait ') ||
        low.contains('recently synced') ||
        low.contains('rate limit') ||
        low.contains('cooldown');
  }

  /// Never surfaces red cooldown banners — silently returns `false` when
  /// inside the manual cooldown window so CUIMS is protected under the hood.
  bool _checkCooldown(String scope) {
    final last = _lastRefreshByScope[scope];
    if (last == null) return true;
    return DateTime.now().difference(last) >= kManualRefreshCooldown;
  }

  /// Brief spin + green checkmark settle when a manual refresh is tapped while
  /// already up to date inside the cooldown window. Zero red error banner.
  Future<void> _settleUpToDate(List<String> sections) async {
    final tracked = sections.isEmpty ? const ['full'] : sections;
    _loadingSections.addAll(tracked);
    _syncActiveSectionsState();
    state = state.copyWith(
      clearError: _isRateLimitMessage(state.errorMessage),
    );
    await Future<void>.delayed(const Duration(milliseconds: 280));
    if (!mounted) return;
    _loadingSections.removeAll(tracked);
    _syncActiveSectionsState();
    _bumpCompletedSeq(tracked);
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

  bool _shouldAttemptSilentRelogin(PortalFailure? failure, PortalAdapter adapter) {
    if (state.preferences.portalId != 'cuims_mohali') return false;
    if (_reloginInProgress || isReloginBlocked) return false;
    final ocrAllowed = state.preferences.autoSolveCaptcha &&
        (state.bundle?.ocrEnabled ?? true);
    if (!ocrAllowed) return false;
    final poisoned = adapter is CuimsMohaliAdapter && adapter.lastSessionPoisoned;
    final sessionDead = failure?.code == PortalErrorCode.sessionExpired ||
        (failure?.code == PortalErrorCode.portalDown && poisoned);
    return sessionDead || poisoned;
  }

  /// Renews an existing [CuimsMohaliAdapter] session in place via Keystore creds
  /// and silent offline OCR (`max 3 attempts`, `>= 0.72` confidence). Used for
  /// one-shot mid-sync / mid-probe recovery when CUIMS poisons a session.
  Future<bool> _renewAdapterInPlace(CuimsMohaliAdapter adapter) async {
    if (_reloginInProgress || isReloginBlocked) return false;
    final ocrAllowed = state.preferences.autoSolveCaptcha &&
        (state.bundle?.ocrEnabled ?? true);
    if (!ocrAllowed) return false;
    final saved = await _creds.readCuimsCredentials();
    if (saved == null) return false;

    _reloginInProgress = true;
    try {
      await adapter.logout();
      await _creds.clearSessionCookies();
      final loginRes = await adapter.login(
        PortalCredentials(uid: saved.$1, password: saved.$2),
        captchaSolver: const _SilentOcrCaptchaSolver(),
      );
      if (loginRes.isErr) {
        _recordReloginFailure(loginRes.failureOrNull?.code);
        return false;
      }
      _resetReloginLatch();
      await _persistCookiesIfLive(adapter);
      return true;
    } finally {
      _reloginInProgress = false;
    }
  }

  /// Performs at most one silent re-login using Keystore-saved credentials and
  /// our pure-Dart Offline Hybrid OCR (`max 3 attempts`, confidence `>= 0.72`).
  /// Latches immediately on `invalidCredentials` or after 2 consecutive failures
  /// so polling cannot hammer CUIMS login or lock a student's account.
  Future<PortalResult<CuimsMohaliAdapter>> _silentReloginOnce({
    String stageLabel = 'Renewing CUIMS session...',
    bool silent = false,
  }) async {
    if (_reloginInvalidCredentialsLatched) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.invalidCredentials,
          message: 'Password changed — Sign in again',
        ),
      );
    }
    if (_reloginInProgress || isReloginBlocked) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Session expired — Sign in',
        ),
      );
    }
    final ocrAllowed = state.preferences.autoSolveCaptcha &&
        (state.bundle?.ocrEnabled ?? true);
    if (!ocrAllowed) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Session expired — Sign in',
        ),
      );
    }
    final saved = await _creds.readCuimsCredentials();
    if (saved == null) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Session expired — Sign in',
        ),
      );
    }

    _reloginInProgress = true;
    try {
      if (!silent) {
        state = state.copyWith(syncStage: stageLabel);
      }
      await _activeAdapter?.logout();
      await _creds.clearSessionCookies();
      final bundle = state.bundle ?? PortalBundle.cuimsDefault();
      final freshAdapter = _createLiveAdapter(bundle) as CuimsMohaliAdapter;
      _activeAdapter = freshAdapter;
      final loginRes = await freshAdapter.login(
        PortalCredentials(uid: saved.$1, password: saved.$2),
        captchaSolver: const _SilentOcrCaptchaSolver(),
      );
      if (loginRes.isErr) {
        final code = loginRes.failureOrNull?.code;
        _recordReloginFailure(code);
        return PortalErr(
          PortalFailure(
            code: code == PortalErrorCode.invalidCredentials
                ? PortalErrorCode.invalidCredentials
                : PortalErrorCode.sessionExpired,
            message: code == PortalErrorCode.invalidCredentials
                ? 'Password changed — Sign in again'
                : 'Session expired — Sign in',
          ),
        );
      }
      _resetReloginLatch();
      await _persistCookiesIfLive(freshAdapter);
      return PortalOk(freshAdapter);
    } finally {
      _reloginInProgress = false;
    }
  }

  Future<void> _maybeRequestNotificationPermissionOnce() async {
    if (_permissionAskedThisRun) return;
    _permissionAskedThisRun = true;
    if (state.preferences.classRemindersEnabled && state.hasSession) {
      await NotificationService.instance.requestPermission();
    }
  }

  Future<void> bootstrap({bool deferPostBootTasks = false}) async {
    try {
      final rawBundle = await rootBundle.loadString('assets/cuims_bundle.json');
      var bundle = PortalBundle.fromJsonString(rawBundle);

      final dir = await getApplicationDocumentsDirectory();
      // iOS preserves Keychain entries across app uninstall/reinstall while
      // wiping the Documents sandbox. Detect fresh installs with a zero-plugin
      // marker file and purge stale Keychain credentials/cookies before boot.
      if (!kIsWeb && Platform.isIOS) {
        final marker = File(p.join(dir.path, '.unify_first_run_v1'));
        if (!await marker.exists()) {
          await _creds.clearCuimsCredentials();
          await _creds.clearSessionCookies();
          await marker.writeAsString('1', flush: true);
        }
      }

      if (_db == null) {
        final key = await _creds.getOrCreateDatabaseKey();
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
      await FirebaseBootstrap.initialize();
      RemoteConfigService.instance.setUpdateListener(
        _applyRemoteConfigSnapshot,
      );
      RemoteConfigService.instance.startRealtimeListener();
      final dismissedBanners =
          await RemoteConfigService.instance.loadDismissedBannerIds();

      final loadedAlerts = await _db!.listAlerts();
      final loadedTasks = await _db!.listTasks();
      _syncTimestampsFile = File(p.join(dir.path, '.unify_section_sync_ts.json'));
      _importantMessagesFile =
          File(p.join(dir.path, '.unify_important_messages.json'));
      _academicCalendarFile =
          File(p.join(dir.path, '.unify_academic_calendar.json'));
      _duoService.attachDocumentsDirectory(dir.path);
      _sessionResultsCache.attachDocumentsDirectory(dir.path);
      await _loadSectionTimestamps();
      final savedImpMsgs = await _loadImportantMessages();
      final initialCalendar = await _loadInitialAcademicCalendar();
      final cachedSessionResults = await _sessionResultsCache.load();
      final initialUid = savedCreds?.$1 ?? savedSnap?.profile.uid ?? '';
      final initialDuoKey =
          initialUid.trim().isNotEmpty ? computeUserKey(initialUid) : '';
      final initialDuoState = initialDuoKey.isNotEmpty
          ? await _duoService.loadCached(initialDuoKey)
          : const DuoLinkState();

      state = state.copyWith(
        isInitialized: true,
        isUnlocked: !prefs.biometricLockEnabled || savedSnap == null,
        bundle: bundle,
        snapshot: savedSnap,
        preferences: prefs,
        alerts: loadedAlerts,
        tasks: loadedTasks,
        readNoticeIds: _db!.readNoticeIds(),
        savedUid: initialUid,
        messMenu: MessMenuService.tryParseCached(prefs.cachedMessMenuJson),
        campusContacts: CampusContactsService.tryParseCached(
          prefs.cachedCampusContactsJson,
        ),
        academicCalendar: initialCalendar,
        duoState: initialDuoState,
        importantMessages: savedImpMsgs,
        dismissedBannerIds: dismissedBanners,
        sessionResults: cachedSessionResults,
      );

      if (!deferPostBootTasks) {
        runPostBootTasks();
      }
    } catch (e) {
      state = state.copyWith(
        isInitialized: true,
        bundle: PortalBundle.cuimsDefault(),
        errorMessage: 'Startup error: $e',
      );
    }
  }

  /// Launches silent background refreshes and reminder scheduling strictly
  /// after the cold-boot fade completes so zero background work steals frames
  /// during the 220ms `FadeTransition`.
  void runPostBootTasks() {
    final savedSnap = state.snapshot;
    final prefs = state.preferences;
    RemoteConfigService.instance.setUpdateListener(_applyRemoteConfigSnapshot);
    RemoteConfigService.instance.startRealtimeListener();
    unawaited(refreshRemoteConfig());
    unawaited(refreshMessMenu());
    unawaited(refreshCampusContacts());
    if (FirebaseBootstrap.isAvailable) {
      unawaited(AppPingService.instance.pingIfNeeded());
    }
    if (savedSnap != null) {
      unawaited(_maybeRequestNotificationPermissionOnce());
      _syncRemindersAndWidget(savedSnap, prefsOverride: prefs);
      if (prefs.portalId == 'cuims_mohali') {
        enqueueThreeTierStartupSync();
      }
      unawaited(syncDuo());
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
    final adapter = _createLiveAdapter(bundle) as CuimsMohaliAdapter;
    _activeAdapter = adapter;
    _firstLoginUserDone = false;
    _firstLoginEnterCompleter = Completer<void>();
    // Keep `isFirstLoginSync` inside AppState so GoRouter/LoginPage rebuilds
    // can NEVER drop FirstLoginSyncView back to the login button mid-sync.
    state = state.copyWith(
      isSyncing: true,
      isFirstLoginSync: true,
      firstLoginDataReady: false,
      syncStage: 'Verifying session…',
      syncProgress: 0.25,
      clearError: true,
      syncWarnings: const [],
    );

    final loginRes = await adapter.login(
      PortalCredentials(uid: uid, password: password),
      captchaSolver: _StageUpdatingCaptchaSolver(
        delegate: captchaSolver,
        onSolving: () => state = state.copyWith(
          isFirstLoginSync: true,
          syncStage: 'Verifying session...',
          syncProgress: 0.25,
        ),
      ),
    );
    if (loginRes.isErr) {
      final f = loginRes.failureOrNull!;
      if (kDebugMode) {
        debugPrint('[AppController] signInCuims failed (${f.code.name}): ${f.message}');
      }
      final friendly = _friendlyLoginError(f);
      state = state.copyWith(
        isSyncing: false,
        isFirstLoginSync: false,
        syncStage: '',
        errorMessage: friendly,
      );
      return PortalErr(PortalFailure(code: f.code, message: friendly));
    }

    _resetReloginLatch();
    await _persistCookiesIfLive(adapter);
    if (rememberCredentials) {
      await _creds.saveCuimsCredentials(uid: uid, password: password);
    }

    final updatedPrefs = state.preferences.copyWith(portalId: 'cuims_mohali');
    state = state.copyWith(
      isFirstLoginSync: true,
      savedUid: uid.trim(),
      syncStage: 'Building attendance...',
      syncProgress: 0.50,
    );

    // Phase 1 critical path (Profile + Attendance + Timetable + Notices).
    // Hold briefly at 1.0 so the completed 4-card Bento snaps visibly before Home.
    final ok = await _runFirstLoginPhase1(
      adapter: adapter,
      incomingUid: uid.trim(),
      updatedPrefs: updatedPrefs,
    );
    if (!ok) {
      return PortalErr(
        PortalFailure(
          code: PortalErrorCode.networkError,
          message: state.errorMessage ?? 'Could not load CUIMS data.',
        ),
      );
    }
    await BackgroundSyncService.schedule(updatedPrefs.backgroundSyncHours);
    unawaited(_maybeRequestNotificationPermissionOnce());
    enqueueBackgroundSync();
    return const PortalOk(null);
  }

  Future<bool> _runFirstLoginPhase1({
    required CuimsMohaliAdapter adapter,
    required String incomingUid,
    required AppPreferences updatedPrefs,
  }) async {
    try {
      final switchingAccount = state.snapshot != null &&
          !isSameStudentUid(state.snapshot, incomingUid);
      if (switchingAccount) {
        await _clearPreviousAccountFilesAndDb();
        state = state.copyWith(
          clearSnapshot: true,
          alerts: const [],
          readNoticeIds: const {},
          importantMessages: const [],
          preferences: state.preferences.copyWith(
            lastSyncChangesJson: const [],
            lastSyncChangesAtIso: '',
          ),
        );
      }
      final prevSnap =
          (switchingAccount || !isSameStudentUid(state.snapshot, incomingUid))
              ? null
              : state.snapshot;

      final res = await adapter.fetchCoreSnapshot(
        previousSnapshot: prevSnap,
        onProgress: (stage, completed, total) {
          final low = stage.toLowerCase();
          final (label, prog) = switch (low) {
            final s when s.contains('profile') || s.contains('notice') || completed >= 3 =>
              ('Finalizing workspace...', 0.92),
            final s when s.contains('timetable') || completed == 2 =>
              ('Mapping timetable...', 0.75),
            _ => ('Building attendance...', 0.50),
          };
          state = state.copyWith(
            isFirstLoginSync: true,
            syncStage: label,
            syncProgress: prog,
          );
        },
      );
      if (res.isErr) {
        final errMsg = res.failureOrNull?.message;
        state = state.copyWith(
          isSyncing: false,
          isFirstLoginSync: false,
          syncStage: '',
          errorMessage: _isRateLimitMessage(errMsg) ? null : errMsg,
        );
        return false;
      }
      await _persistCookiesIfLive(adapter);
      final snap = res.dataOrNull!;
      final uidMismatch = prevSnap != null && !isSameStudentUid(prevSnap, snap.profile.uid);
      if (uidMismatch) {
        await _clearPreviousAccountFilesAndDb();
      }
      final effectivePrevSnap = uidMismatch ? null : prevSnap;
      await _markSectionsSynced(['attendance', 'timetable', 'notices']);

      // Smart handoff: turn top pill green and wait cleanly if the user is
      // still answering setup cards; otherwise transition immediately into Home.
      state = state.copyWith(
        isFirstLoginSync: true,
        firstLoginDataReady: true,
        syncStage: 'Workspace Ready ✓',
        syncProgress: 1.0,
      );
      if (!_firstLoginUserDone) {
        final waiter = _firstLoginEnterCompleter;
        if (waiter != null && !waiter.isCompleted) {
          await waiter.future;
        }
      }
      if (!mounted) return true;

      // Preserve every preference the user just tapped during interactive setup!
      final finalPrefs = state.preferences.copyWith(portalId: 'cuims_mohali');
      _db?.savePreferences(finalPrefs);
      final diffPrefs = _recordSyncDiffForPrefs(finalPrefs, effectivePrevSnap, snap);
      final nextPrefs = _evaluateAndDispatchSmartAlerts(
        previous: effectivePrevSnap,
        next: snap,
        prefs: diffPrefs,
      );
      final _ = await _db?.saveSnapshot(snap) ?? const <ChangeAlert>[];
      final alerts = await _db?.listAlerts() ?? const [];
      final impMsgs = await _saveImportantMessagesFromSnapshot(
        snap,
        allowReplaceWithEmpty: switchingAccount || uidMismatch,
      );

      state = state.copyWith(
        isSyncing: false,
        isFirstLoginSync: false,
        firstLoginDataReady: false,
        snapshot: snap,
        preferences: nextPrefs,
        syncStage: '',
        syncProgress: 1.0,
        alerts: alerts,
        syncWarnings: snap.syncWarnings,
        importantMessages: impMsgs,
      );
      _firstLoginEnterCompleter = null;
      _firstLoginUserDone = false;
      unawaited(refreshMessMenu());
      unawaited(refreshCampusContacts());
      _syncRemindersAndWidget(snap, prefsOverride: nextPrefs);
      unawaited(syncDuo(force: true));
      return true;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        isFirstLoginSync: false,
        syncStage: '',
        errorMessage: _isRateLimitMessage('$e') ? null : '$e',
      );
      return false;
    }
  }

  Future<void> _clearPreviousAccountFilesAndDb() async {
    _sectionLastSyncedAt.clear();
    if (_syncTimestampsFile != null && await _syncTimestampsFile!.exists()) {
      try {
        await _syncTimestampsFile!.delete();
      } catch (_) {}
    }
    if (_importantMessagesFile != null &&
        await _importantMessagesFile!.exists()) {
      try {
        await _importantMessagesFile!.delete();
      } catch (_) {}
    }
    await _sessionResultsCache.clear();
    _db?.clearAccountData();
  }

  Future<void> refreshSnapshot({
    bool bypassCooldown = false,
    bool silent = false,
    double progressBase = 0.05,
    double progressSpan = 0.90,
  }) async {
    if (state.isSyncing) return;
    if (!bypassCooldown && !_checkCooldown('full')) {
      if (!silent) await _settleUpToDate(const ['full']);
      return;
    }
    _lastRefreshByScope['full'] = DateTime.now();

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    var adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);

    if (!silent) {
      state = state.copyWith(
        isSyncing: true,
        syncStage: progressBase > 0.2
            ? "Loading today's classes & attendance..."
            : 'Refreshing academic data...',
        syncProgress: progressBase,
        clearError: true,
        syncWarnings: const [],
      );
    }

    double mapProgress(int completed, int total) {
      if (total <= 0) return progressBase;
      return (progressBase + (completed / total) * progressSpan).clamp(0.0, 1.0);
    }

    try {
      var res = adapter is CuimsMohaliAdapter
          ? await adapter.fetchCoreSnapshot(
              previousSnapshot: state.snapshot,
              onProgress: (stage, completed, total) {
                if (!silent) {
                  state = state.copyWith(
                    syncStage: stage,
                    syncProgress: mapProgress(completed, total),
                  );
                }
              },
            )
          : await adapter.fetchFullSnapshot(
              previousSnapshot: state.snapshot,
              onProgress: (stage, completed, total) {
                if (!silent) {
                  state = state.copyWith(
                    syncStage: stage,
                    syncProgress: mapProgress(completed, total),
                  );
                }
              },
            );
      if (_shouldAttemptSilentRelogin(res.failureOrNull, adapter) && res.isErr) {
        final renewed = await _silentReloginOnce(silent: silent);
        if (renewed.isOk) {
          adapter = renewed.dataOrNull!;
          res = await renewed.dataOrNull!.fetchCoreSnapshot(
            previousSnapshot: state.snapshot,
            onProgress: (stage, completed, total) {
              if (!silent) {
                state = state.copyWith(
                  syncStage: stage,
                  syncProgress: mapProgress(completed, total),
                );
              }
            },
          );
        } else {
          res = PortalErr(renewed.failureOrNull!);
        }
      }
      if (res.isErr) {
        final errMsg = res.failureOrNull?.message;
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage:
              silent || _isRateLimitMessage(errMsg) ? null : errMsg,
        );
        return;
      }
      await _persistCookiesIfLive(adapter);
      final snap = res.dataOrNull!;
      final prevSnap = state.snapshot;
      final diffPrefs = _recordSyncDiff(prevSnap, snap);
      final nextPrefs = _evaluateAndDispatchSmartAlerts(
        previous: prevSnap,
        next: snap,
        prefs: diffPrefs,
      );
      final _ = await _db?.saveSnapshot(snap) ?? const <ChangeAlert>[];
      final alerts = await _db?.listAlerts() ?? const [];
      final impMsgs = await _saveImportantMessagesFromSnapshot(snap);
      state = state.copyWith(
        isSyncing: false,
        snapshot: snap,
        preferences: nextPrefs,
        syncStage: '',
        syncProgress: 1.0,
        alerts: alerts,
        syncWarnings: silent ? state.syncWarnings : snap.syncWarnings,
        importantMessages: impMsgs,
      );
      _bumpCompletedSeq(const ['full']);
      unawaited(refreshRemoteConfig(force: !silent));
      unawaited(refreshMessMenu());
      _syncRemindersAndWidget(snap, prefsOverride: nextPrefs);
      if (state.preferences.portalId == 'cuims_mohali') {
        enqueueBackgroundSync();
      }
    } catch (e, st) {
      unawaited(
        CrashReporter.recordNonFatal(
          e,
          st,
          contextTag: 'refresh_snapshot',
          safeMeta: {
            'stay_mode': state.preferences.stayMode,
            'portal_screen': 'full',
            'parser_stage': 'sync',
          },
        ),
      );
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        errorMessage: silent || _isRateLimitMessage('$e') ? null : '$e',
      );
    }
  }

  /// Runs a full slow-pace sync across all 10+ CUIMS tabs (used by "Sync All Tabs"
  /// and the debug-only "Run Slow-Pace All-Tabs Probe" in Settings).
  Future<PortalResult<AcademicSnapshot>> refreshFullAllTabs({
    bool bypassCooldown = false,
    bool resetDebugProbe = false,
  }) async {
    if (!bypassCooldown && !_checkCooldown('full_all')) {
      await _settleUpToDate(const ['full']);
      return PortalErr(
        const PortalFailure(
          code: PortalErrorCode.cancelled,
          message: 'Up to date',
        ),
      );
    }
    _lastRefreshByScope['full_all'] = DateTime.now();

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    if (kDebugMode && resetDebugProbe) {
      await _debugCapture.resetSession();
      _activeAdapter = _createLiveAdapter(bundle);
    }
    final adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);

    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Syncing all tabs (slow pace)...',
      syncProgress: 0.05,
      clearError: true,
      syncWarnings: const [],
    );
    try {
      final res = adapter is CuimsMohaliAdapter
          ? await adapter.fetchFullSnapshot(
              previousSnapshot: state.snapshot,
              onSessionPoisoned: () => _renewAdapterInPlace(adapter),
              onProgress: (stage, completed, total) {
                state = state.copyWith(
                  syncStage: stage,
                  syncProgress: total > 0 ? completed / total : 0,
                );
              },
            )
          : await adapter.fetchFullSnapshot(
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
        return res;
      }
      await _persistCookiesIfLive(adapter);
      final snap = res.dataOrNull!;
      final prevSnap = state.snapshot;
      final diffPrefs = _recordSyncDiff(prevSnap, snap);
      final nextPrefs = _evaluateAndDispatchSmartAlerts(
        previous: prevSnap,
        next: snap,
        prefs: diffPrefs,
      );
      final _ = await _db?.saveSnapshot(snap) ?? const <ChangeAlert>[];
      final alerts = await _db?.listAlerts() ?? const [];
      final impMsgs = await _saveImportantMessagesFromSnapshot(snap);
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        syncProgress: 1.0,
        snapshot: snap,
        preferences: nextPrefs,
        alerts: alerts,
        syncWarnings: snap.syncWarnings,
        importantMessages: impMsgs,
      );
      _syncRemindersAndWidget(snap, prefsOverride: nextPrefs);
      return res;
    } catch (e) {
      state = state.copyWith(isSyncing: false, syncStage: '', errorMessage: '$e');
      return PortalErr(
        PortalFailure(code: PortalErrorCode.networkError, message: '$e'),
      );
    }
  }

  /// Runs the debug-only 12-step All-Tabs Verification Probe.
  /// Always enables debug capture, bypasses the 60s manual cooldown, mints a fresh
  /// session via silent OCR re-login if the current session is stale/poisoned, and
  /// guarantees `isSyncing` and `isProbeRunning` reset cleanly in `finally`.
  Future<
      PortalResult<
          ({
            AcademicSnapshot snapshot,
            int capturedCount,
            int totalCount,
          })>> runAllTabsProbe() async {
    if (!kDebugMode) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.unsupported,
          message: 'Debug builds only.',
        ),
      );
    }
    if (!state.hasSession) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Sign in to CUIMS first to run the All-Tabs Verification Probe.',
        ),
      );
    }
    if (state.isProbeRunning) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.cancelled,
          message: 'All-Tabs Verification Probe is already running.',
        ),
      );
    }

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    if (!state.debugCaptureEnabled) {
      state = state.copyWith(debugCaptureEnabled: true);
    }
    await _debugCapture.resetSession();
    state = state.copyWith(
      isSyncing: true,
      isProbeRunning: true,
      syncStage: 'Checking CUIMS session...',
      syncProgress: 0.02,
      clearError: true,
      syncWarnings: const [],
    );

    try {
      final wasPoisoned =
          _activeAdapter is CuimsMohaliAdapter &&
              (_activeAdapter as CuimsMohaliAdapter).lastSessionPoisoned;
      var adapter = _createLiveAdapter(bundle) as CuimsMohaliAdapter;
      _activeAdapter = adapter;
      await _hydrateCookiesIfLive(adapter);

      final alive = !wasPoisoned && await adapter.hasValidSession();
      if (!alive) {
        final renewed = await _silentReloginOnce(
          stageLabel: 'Renewing clean CUIMS session (OCR)...',
        );
        if (renewed.isErr) {
          final msg = renewed.failureOrNull?.message ?? 'Session expired — Sign in';
          state = state.copyWith(errorMessage: msg);
          return PortalErr(renewed.failureOrNull!);
        }
        adapter = renewed.dataOrNull!;
      }

      final res = await adapter.runAllTabsProbe(
        previousSnapshot: state.snapshot,
        onSessionPoisoned: () => _renewAdapterInPlace(adapter),
        onProgress: (stage, completed, total) {
          state = state.copyWith(
            syncStage: stage,
            syncProgress: total > 0 ? completed / total : 0,
          );
        },
      );
      if (res.isErr) {
        state = state.copyWith(errorMessage: res.failureOrNull?.message);
        return res;
      }
      await _persistCookiesIfLive(adapter);
      final data = res.dataOrNull!;
      await _db?.saveSnapshot(data.snapshot);
      final alerts = await _db?.listAlerts() ?? const [];
      state = state.copyWith(
        snapshot: data.snapshot,
        alerts: alerts,
        syncWarnings: data.snapshot.syncWarnings,
        syncProgress: 1.0,
      );
      unawaited(
        WidgetSyncService.syncSnapshot(
          snapshot: data.snapshot,
          prefs: state.preferences,
          messMenu: state.messMenu,
          academicCalendar: state.academicCalendar,
          importantMessages: state.resolvedImportantMessages,
          duoState: state.duoState,
        ),
      );
      unawaited(refreshMessMenu());
      return res;
    } catch (e) {
      state = state.copyWith(errorMessage: '$e');
      return PortalErr(
        PortalFailure(code: PortalErrorCode.networkError, message: '$e'),
      );
    } finally {
      state = state.copyWith(
        isSyncing: false,
        isProbeRunning: false,
        syncStage: '',
      );
    }
  }

  /// Enqueues secondary CUIMS sections (`Marks -> Results -> Fees -> Datesheet ->
  /// Notices -> Leaves -> MOOCs`) for silent background hydration spaced at
  /// least 4.5s apart so `AspxPageRateLimiter` is never tripped.
  void enqueueBackgroundSync({
    List<String> sections = _kBackgroundQueueOrder,
    bool force = false,
  }) {
    final snap = state.snapshot;
    if (snap == null) return;
    if (state.preferences.portalId != 'cuims_mohali') return;

    var added = false;
    for (final section in sections) {
      if (!force && _hasSectionData(snap, section)) continue;
      if (_loadingSections.contains(section) || _bgQueue.contains(section)) {
        continue;
      }
      _bgQueue.add(section);
      added = true;
    }
    if ((added || _bgQueue.isNotEmpty) && !_bgQueueRunning) {
      unawaited(_drainBackgroundQueue());
    }
  }

  /// Smart 3-tier startup schedule:
  /// - Tier 1 (every app start): silently refresh `attendance`, `marks`, `notices`.
  /// - Tier 2 (24h TTL): silently append `timetable`, `results`, `fees`,
  ///   `dateSheet`, `leaves`, `moocs` if missing or older than 24 hours.
  void enqueueThreeTierStartupSync() {
    final snap = state.snapshot;
    if (snap == null) return;
    if (state.preferences.portalId != 'cuims_mohali') return;

    final now = DateTime.now().toUtc();
    final queueList = <String>[..._kTier1Sections];
    for (final section in _kTier2Sections) {
      final last = _sectionLastSyncedAt[section];
      final stale = last == null || now.difference(last) >= kDailySectionTtl;
      if (stale || !_hasSectionData(snap, section)) {
        queueList.add(section);
      }
    }
    enqueueBackgroundSync(sections: queueList, force: true);
  }

  void _syncActiveSectionsState() {
    final combined = <String>{..._loadingSections, ..._bgQueue};
    if (!setEquals(combined, state.activeSections)) {
      state = state.copyWith(activeSections: combined);
    }
  }

  void _bumpCompletedSeq(List<String> sections) {
    if (sections.isEmpty) return;
    final next = Map<String, int>.from(state.sectionCompletedSeq);
    for (final s in sections) {
      next[s] = (next[s] ?? 0) + 1;
    }
    state = state.copyWith(sectionCompletedSeq: next);
  }

  Future<List<String>> _loadImportantMessages() async {
    final f = _importantMessagesFile;
    if (f == null || !await f.exists()) return const [];
    try {
      final raw = jsonDecode(await f.readAsString());
      if (raw is List) {
        return raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<List<String>> _saveImportantMessagesFromSnapshot(
    AcademicSnapshot snap, {
    bool allowReplaceWithEmpty = false,
  }) async {
    final msgs = snap.notices
        .where((n) => n.category.toLowerCase() == 'important')
        .map((n) => (n.body.trim().isNotEmpty ? n.body : n.title).trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (msgs.isEmpty && !allowReplaceWithEmpty) {
      return state.importantMessages;
    }
    final f = _importantMessagesFile;
    if (f != null) {
      try {
        if (msgs.isEmpty && await f.exists()) {
          await f.delete();
        } else if (msgs.isNotEmpty) {
          await f.writeAsString(jsonEncode(msgs), flush: true);
        }
      } catch (_) {}
    }
    return msgs;
  }

  Future<void> _loadSectionTimestamps() async {
    final f = _syncTimestampsFile;
    if (f == null || !await f.exists()) return;
    try {
      final raw = jsonDecode(await f.readAsString());
      if (raw is Map) {
        _sectionLastSyncedAt.clear();
        for (final entry in raw.entries) {
          final ms = entry.value;
          if (entry.key is String && ms is num) {
            _sectionLastSyncedAt[entry.key as String] =
                DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _markSectionsSynced(List<String> sections) async {
    final now = DateTime.now().toUtc();
    for (final s in sections) {
      _sectionLastSyncedAt[s] = now;
    }
    final f = _syncTimestampsFile;
    if (f == null) return;
    try {
      final map = {
        for (final e in _sectionLastSyncedAt.entries)
          e.key: e.value.millisecondsSinceEpoch,
      };
      await f.writeAsString(jsonEncode(map), flush: true);
    } catch (_) {}
  }

  bool _hasSectionData(AcademicSnapshot snap, String section) =>
      switch (section) {
        'attendance' => snap.attendance.isNotEmpty,
        'timetable' => snap.timetable.isNotEmpty,
        'marks' => snap.marks.isNotEmpty,
        'results' => snap.results.isNotEmpty,
        'dateSheet' => snap.dateSheet.isNotEmpty,
        'courses' => snap.courses.isNotEmpty,
        'fees' => snap.feeSummary != null,
        'hostel' => snap.hostel != null,
        'leaves' => snap.leaves.isNotEmpty,
        'notices' => snap.notices.isNotEmpty,
        'moocs' => snap.moocCoordinators.isNotEmpty,
        _ => true,
      };

  void _cancelBackgroundQueue() {
    _bgQueueCancelled = true;
    _bgQueue.clear();
    _syncActiveSectionsState();
  }

  Future<void> _drainBackgroundQueue() async {
    if (_bgQueueRunning) return;
    _bgQueueRunning = true;
    _bgQueueCancelled = false;
    _syncActiveSectionsState();
    try {
      while (_bgQueue.isNotEmpty && !_bgQueueCancelled && mounted) {
        // Yield cleanly whenever foreground sync, probe, or relogin is active.
        if (state.isSyncing || state.isProbeRunning || _reloginInProgress) {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          continue;
        }
        final last = _lastBgFetchAt;
        if (last != null) {
          final elapsed = DateTime.now().difference(last);
          if (elapsed < kBackgroundQueueSpacing) {
            await Future<void>.delayed(kBackgroundQueueSpacing - elapsed);
            continue;
          }
        }
        if (_bgQueueCancelled || !mounted || state.snapshot == null) {
          break;
        }
        final section = _bgQueue.removeAt(0);
        if (_loadingSections.contains(section)) continue;
        _loadingSections.add(section);
        _syncActiveSectionsState();
        try {
          final keepGoing = await _fetchSectionSilently(section);
          _lastBgFetchAt = DateTime.now();
          if (!keepGoing) break;
        } finally {
          _loadingSections.remove(section);
          _syncActiveSectionsState();
        }
      }
    } finally {
      _bgQueueRunning = false;
      _syncActiveSectionsState();
    }
  }

  Future<PortalResult<AcademicSnapshot>> _executeSectionFetch(
    PortalAdapter a,
    AcademicSnapshot current,
    String section,
  ) =>
      switch (section) {
        'attendance' => () async {
            final r = await a.fetchAttendance();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(attendance: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'timetable' => () async {
            final r = await a.fetchTimetable();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(timetable: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'marks' => () async {
            final r = await a.fetchMarks();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(marks: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'results' => () async {
            final r = await a.fetchResults();
            if (r.isErr) {
              return PortalErr<AcademicSnapshot>(r.failureOrNull!);
            }
            if (a is CuimsMohaliAdapter) {
              await _syncSessionResultsIncremental(a, current.profile.uid);
            }
            return PortalOk(
              current.copyWith(
                results: r.dataOrNull!,
                fetchedAt: DateTime.now(),
              ),
            );
          }(),
        'dateSheet' => () async {
            final r = await a.fetchDateSheet();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(dateSheet: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'courses' => () async {
            final r = await a.fetchCourses();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(courses: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'fees' => () async {
            final r = await a.fetchFeeStatements();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(feeSummary: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'hostel' => () async {
            final r = await a.fetchHostelDetails();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(hostel: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'leaves' => () async {
            final r = await a.fetchLeaves();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(leaves: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'notices' => () async {
            final r = await a.fetchNotices();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(notices: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        'moocs' => () async {
            final r = await a.fetchMoocCoordinators();
            return r.isErr
                ? PortalErr<AcademicSnapshot>(r.failureOrNull!)
                : PortalOk(current.copyWith(moocCoordinators: r.dataOrNull!, fetchedAt: DateTime.now()));
          }(),
        _ => Future.value(PortalOk(current)),
      };

  /// Fetches a single section silently in the background into encrypted SQLite.
  /// Never flips `isSyncing`, never shows red cooldown/error banners. Returns
  /// `false` if authentication failed fatally so the queue stops cleanly.
  Future<bool> _fetchSectionSilently(String section) async {
    final current = state.snapshot;
    if (current == null) return false;
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    var adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);
    try {
      var res = await _executeSectionFetch(adapter, current, section);
      if (res.isErr && _shouldAttemptSilentRelogin(res.failureOrNull, adapter)) {
        final renewed = await _silentReloginOnce(silent: true);
        if (renewed.isOk) {
          adapter = renewed.dataOrNull!;
          res = await _executeSectionFetch(adapter, current, section);
        } else {
          // Stop queue cleanly if OCR failed 3x or password was rejected.
          if (renewed.failureOrNull?.code ==
              PortalErrorCode.invalidCredentials) {
            state = state.copyWith(
              errorMessage: renewed.failureOrNull?.message,
            );
          }
          return false;
        }
      }
      if (res.isErr || !mounted) return true;
      await _persistCookiesIfLive(adapter);
      final latest = state.snapshot;
      if (latest == null) return false;
      final fetched = res.dataOrNull!;
      final merged = _mergeSingleSection(latest, fetched, section);
      await _db?.saveSnapshot(merged);
      await _markSectionsSynced([section]);
      final nextImpMsgs = section == 'notices'
          ? await _saveImportantMessagesFromSnapshot(merged)
          : state.importantMessages;
      state = state.copyWith(
        snapshot: merged,
        alerts: await _db?.listAlerts() ?? state.alerts,
        importantMessages: nextImpMsgs,
      );
      if (section == 'timetable' ||
          section == 'attendance' ||
          section == 'notices' ||
          section == 'dateSheet') {
        unawaited(
          WidgetSyncService.syncSnapshot(
            snapshot: merged,
            prefs: state.preferences,
            messMenu: state.messMenu,
            academicCalendar: state.academicCalendar,
            importantMessages: state.resolvedImportantMessages,
            duoState: state.duoState,
          ),
        );
      }
      if (section == 'timetable' || section == 'notices' || section == 'dateSheet') {
        _syncRemindersAndWidget(
          merged,
          pushWidget: false,
        );
      }
      if (section == 'timetable' && state.duoState.isPaired) {
        unawaited(syncDuo());
      }
      _bumpCompletedSeq([section]);
      return true;
    } catch (e, st) {
      unawaited(
        CrashReporter.recordNonFatal(
          e,
          st,
          contextTag: 'bg_section_sync',
          safeMeta: {
            'stay_mode': state.preferences.stayMode,
            'portal_screen': section,
            'parser_stage': 'background_queue',
          },
        ),
      );
      return true;
    }
  }

  AcademicSnapshot _mergeSingleSection(
    AcademicSnapshot latest,
    AcademicSnapshot fetched,
    String section,
  ) =>
      switch (section) {
        'attendance' => latest.copyWith(attendance: fetched.attendance, fetchedAt: DateTime.now()),
        'timetable' => latest.copyWith(timetable: fetched.timetable, fetchedAt: DateTime.now()),
        'marks' => latest.copyWith(marks: fetched.marks, fetchedAt: DateTime.now()),
        'results' => latest.copyWith(results: fetched.results, fetchedAt: DateTime.now()),
        'dateSheet' => latest.copyWith(dateSheet: fetched.dateSheet, fetchedAt: DateTime.now()),
        'courses' => latest.copyWith(courses: fetched.courses, fetchedAt: DateTime.now()),
        'fees' => latest.copyWith(feeSummary: fetched.feeSummary, fetchedAt: DateTime.now()),
        'hostel' => latest.copyWith(hostel: fetched.hostel, fetchedAt: DateTime.now()),
        'leaves' => latest.copyWith(leaves: fetched.leaves, fetchedAt: DateTime.now()),
        'notices' => latest.copyWith(notices: fetched.notices, fetchedAt: DateTime.now()),
        'moocs' => latest.copyWith(moocCoordinators: fetched.moocCoordinators, fetchedAt: DateTime.now()),
        _ => latest,
      };

  /// Lazily loads a single tab on first visit if not yet cached in live mode.
  /// If the tab is already queued for silent background hydration, prioritizes
  /// it to the front of the queue without launching a duplicate request.
  Future<void> ensureSectionLoaded(String section) async {
    final snap = state.snapshot;
    if (snap == null) return;
    if (_hasSectionData(snap, section)) return;
    if (_loadingSections.contains(section)) return;

    if (_bgQueueRunning || _bgQueue.contains(section)) {
      _bgQueue.remove(section);
      _bgQueue.insert(0, section);
      _syncActiveSectionsState();
      if (!_bgQueueRunning) {
        unawaited(_drainBackgroundQueue());
      }
      return;
    }
    if (state.isSyncing) return;

    _loadingSections.add(section);
    _syncActiveSectionsState();
    try {
      await refreshSectionNow(section, bypassCooldown: true, silent: true);
    } finally {
      _loadingSections.remove(section);
      _syncActiveSectionsState();
    }
  }

  /// Tier 3: User-triggered force refresh bypassing the 24-hour TTL.
  /// Moves the section to the front of the queue if a queue pass is active,
  /// otherwise fetches it immediately with spinning + checkmark feedback.
  Future<void> forceRefreshSection(String section) async {
    if (state.snapshot == null) return;
    if (_loadingSections.contains(section)) return;
    if (_bgQueueRunning) {
      _bgQueue.remove(section);
      _bgQueue.insert(0, section);
      _syncActiveSectionsState();
      return;
    }
    _loadingSections.add(section);
    _syncActiveSectionsState();
    try {
      await refreshSectionNow(section, bypassCooldown: true, silent: true);
    } finally {
      _loadingSections.remove(section);
      _syncActiveSectionsState();
    }
  }

  Future<void> refreshSectionNow(
    String section, {
    bool bypassCooldown = false,
    bool silent = false,
  }) async {
    final current = state.snapshot;
    if (current == null) return;
    if (!bypassCooldown && !_checkCooldown(section)) {
      if (!silent) await _settleUpToDate([section]);
      return;
    }
    _lastRefreshByScope[section] = DateTime.now();

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    var adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);

    if (!silent) {
      state = state.copyWith(
        isSyncing: true,
        syncStage: 'Syncing $section...',
        syncProgress: 0.4,
        clearError: true,
      );
    }
    try {
      var res = await _executeSectionFetch(adapter, current, section);
      if (res.isErr && _shouldAttemptSilentRelogin(res.failureOrNull, adapter)) {
        final renewed = await _silentReloginOnce(silent: silent);
        if (renewed.isOk) {
          adapter = renewed.dataOrNull!;
          res = await _executeSectionFetch(adapter, current, section);
        } else {
          res = PortalErr(renewed.failureOrNull!);
        }
      }

      if (res.isErr) {
        final errMsg = res.failureOrNull?.message;
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage:
              silent || _isRateLimitMessage(errMsg) ? null : errMsg,
        );
        return;
      }
      await _persistCookiesIfLive(adapter);
      final updated = res.dataOrNull!;
      await _db?.saveSnapshot(updated);
      await _markSectionsSynced([section]);
      final nextImpMsgs = section == 'notices'
          ? await _saveImportantMessagesFromSnapshot(updated)
          : state.importantMessages;
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        syncProgress: 1.0,
        snapshot: updated,
        alerts: await _db?.listAlerts() ?? state.alerts,
        importantMessages: nextImpMsgs,
      );
      if (section == 'timetable' ||
          section == 'attendance' ||
          section == 'notices' ||
          section == 'dateSheet') {
        _syncRemindersAndWidget(
          updated,
          pushWidget: true,
        );
      }
      _bumpCompletedSeq([section]);
    } catch (e, st) {
      unawaited(
        CrashReporter.recordNonFatal(
          e,
          st,
          contextTag: 'section_refresh',
          safeMeta: {
            'stay_mode': state.preferences.stayMode,
            'portal_screen': section,
            'parser_stage': 'on_demand',
          },
        ),
      );
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        errorMessage: silent || _isRateLimitMessage('$e') ? null : '$e',
      );
    }
  }

  Future<void> refreshAttendance() => _refreshSection(
        scope: 'attendance',
        label: 'attendance',
        bypassCooldown: true,
        trackSections: const ['attendance'],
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
        bypassCooldown: true,
        trackSections: const ['timetable'],
        run: (adapter, current) async {
          final res = await adapter.fetchTimetable();
          if (res.isErr) return PortalErr(res.failureOrNull!);
          final next = current.copyWith(
            timetable: res.dataOrNull!,
            fetchedAt: DateTime.now(),
          );
          unawaited(
            WidgetSyncService.syncSnapshot(
              snapshot: next,
              prefs: state.preferences,
              messMenu: state.messMenu,
              academicCalendar: state.academicCalendar,
              importantMessages: state.resolvedImportantMessages,
              duoState: state.duoState,
            ),
          );
          unawaited(
            NotificationService.instance.scheduleNextClassReminders(
              timetable: next.timetable,
              minutesBefore: state.preferences.classReminderMinutes,
              enabled: state.preferences.classRemindersEnabled,
            ),
          );
          if (state.duoState.isPaired) {
            unawaited(syncDuo(timetableOverride: next.timetable));
          }
          return PortalOk(next);
        },
      );

  Future<void> _syncSessionResultsIncremental(
    CuimsMohaliAdapter adapter,
    String fallbackUid,
  ) async {
    try {
      final uid = state.savedUid.trim().isNotEmpty
          ? state.savedUid.trim()
          : fallbackUid.trim();
      final cachedLabels = state.sessionResults
          .map((e) => e.session.trim())
          .where((s) => s.isNotEmpty)
          .toSet();
      final sessRes = await adapter.fetchSessionResults(
        uid: uid,
        fullScan: false,
        cachedSessions: cachedLabels,
      );
      if (sessRes.isErr || !mounted) return;
      final incoming = sessRes.dataOrNull!;
      if (incoming.isEmpty) return;
      final merged = await _sessionResultsCache.mergeAndSave(
        state.sessionResults,
        incoming,
      );
      if (!mounted) return;
      state = state.copyWith(sessionResults: merged);
    } catch (_) {}
  }

  Future<void> refreshMarksAndResults() => _refreshSection(
        scope: 'academics',
        label: 'marks & results',
        bypassCooldown: true,
        trackSections: const ['marks', 'results'],
        run: (adapter, current) async {
          final marksRes = await adapter.fetchMarks();
          final resultsRes = await adapter.fetchResults();
          if (marksRes.isErr && resultsRes.isErr) {
            return PortalErr(marksRes.failureOrNull!);
          }
          if (resultsRes.isOk && adapter is CuimsMohaliAdapter) {
            final uid = state.savedUid.trim().isNotEmpty
                ? state.savedUid.trim()
                : current.profile.uid.trim();
            final cachedLabels = state.sessionResults
                .map((e) => e.session.trim())
                .where((s) => s.isNotEmpty)
                .toSet();
            try {
              final sessRes = await adapter.fetchSessionResults(
                uid: uid,
                fullScan: false,
                cachedSessions: cachedLabels,
              );
              if (sessRes.isOk && sessRes.dataOrNull!.isNotEmpty) {
                final merged = await _sessionResultsCache.mergeAndSave(
                  state.sessionResults,
                  sessRes.dataOrNull!,
                );
                if (mounted) {
                  state = state.copyWith(sessionResults: merged);
                }
              }
            } catch (_) {}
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

  /// Scans every admission-relevant CUIMS Session (`Regular`, `Reappear`,
  /// `Improvement`, etc.) on demand and merges them into `.unify_session_results.json`.
  Future<void> scanAllResultSessions() async {
    final current = state.snapshot;
    if (current == null || state.isScanningAllSessions) return;

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    var adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    if (adapter is! CuimsMohaliAdapter) return;

    await _hydrateCookiesIfLive(adapter);
    _loadingSections.add('results');
    _syncActiveSectionsState();
    state = state.copyWith(
      isScanningAllSessions: true,
      sessionScanProgress: 'Loading official results...',
      clearError: true,
    );

    try {
      final uid = state.savedUid.trim().isNotEmpty
          ? state.savedUid.trim()
          : current.profile.uid.trim();

      Future<
          PortalResult<
              ({
                List<SemesterResult>? finalResults,
                List<SessionResultEntry> sessions,
              })>> runScan(CuimsMohaliAdapter a) async {
        final finalRes = await a.fetchResults();
        if (finalRes.isErr &&
            finalRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
          return PortalErr(finalRes.failureOrNull!);
        }
        final sessRes = await a.fetchSessionResults(
          uid: uid,
          fullScan: true,
          onProgress: (stage, _, __) {
            if (mounted) {
              state = state.copyWith(sessionScanProgress: stage);
            }
          },
        );
        if (sessRes.isErr) {
          if (sessRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
            return PortalErr(sessRes.failureOrNull!);
          }
          return PortalOk((
            finalResults: finalRes.dataOrNull,
            sessions: const <SessionResultEntry>[],
          ));
        }
        return PortalOk((
          finalResults: finalRes.dataOrNull,
          sessions: sessRes.dataOrNull!,
        ));
      }

      var scanRes = await runScan(adapter);
      if (scanRes.isErr &&
          _shouldAttemptSilentRelogin(scanRes.failureOrNull, adapter)) {
        final renewed = await _silentReloginOnce();
        if (renewed.isOk) {
          adapter = renewed.dataOrNull!;
          scanRes = await runScan(adapter);
        }
      }

      if (scanRes.isOk && mounted) {
        await _persistCookiesIfLive(adapter);
        final data = scanRes.dataOrNull!;
        final nextSessions = data.sessions.isNotEmpty
            ? await _sessionResultsCache.mergeAndSave(
                state.sessionResults,
                data.sessions,
              )
            : state.sessionResults;
        final latestSnap = state.snapshot ?? current;
        final nextSnap = data.finalResults != null
            ? latestSnap.copyWith(
                results: data.finalResults!,
                fetchedAt: DateTime.now(),
              )
            : latestSnap;
        if (data.finalResults != null) {
          await _db?.saveSnapshot(nextSnap);
        }
        await _markSectionsSynced(const ['results']);
        if (mounted) {
          state = state.copyWith(
            snapshot: nextSnap,
            sessionResults: nextSessions,
            isScanningAllSessions: false,
            sessionScanProgress: '',
          );
          _bumpCompletedSeq(const ['results']);
        }
      } else if (mounted) {
        state = state.copyWith(
          isScanningAllSessions: false,
          sessionScanProgress: '',
        );
      }
    } catch (_) {
      if (mounted) {
        state = state.copyWith(
          isScanningAllSessions: false,
          sessionScanProgress: '',
        );
      }
    } finally {
      _loadingSections.remove('results');
      if (mounted) {
        _syncActiveSectionsState();
      }
    }
  }

  Future<void> _refreshSection({
    required String scope,
    required String label,
    bool bypassCooldown = false,
    List<String> trackSections = const [],
    required Future<PortalResult<AcademicSnapshot>> Function(
      PortalAdapter adapter,
      AcademicSnapshot current,
    ) run,
  }) async {
    final current = state.snapshot;
    if (current == null) return refreshSnapshot();
    final tracked = trackSections.isEmpty ? [scope] : trackSections;
    if (!bypassCooldown && !_checkCooldown(scope)) {
      await _settleUpToDate(tracked);
      return;
    }
    _lastRefreshByScope[scope] = DateTime.now();

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    var adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);

    _loadingSections.addAll(tracked);
    _syncActiveSectionsState();
    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Syncing $label...',
      syncProgress: 0.4,
      clearError: true,
    );
    try {
      var res = await run(adapter, current);
      if (res.isErr && _shouldAttemptSilentRelogin(res.failureOrNull, adapter)) {
        final renewed = await _silentReloginOnce();
        if (renewed.isOk) {
          adapter = renewed.dataOrNull!;
          res = await run(adapter, current);
        } else {
          res = PortalErr(renewed.failureOrNull!);
        }
      }
      if (res.isErr) {
        final errMsg = res.failureOrNull?.message;
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage: _isRateLimitMessage(errMsg) ? null : errMsg,
        );
        return;
      }
      await _persistCookiesIfLive(adapter);
      final updated = res.dataOrNull!;
      await _db?.saveSnapshot(updated);
      await _markSectionsSynced(tracked);
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        syncProgress: 1.0,
        snapshot: updated,
        alerts: await _db?.listAlerts() ?? state.alerts,
        syncWarnings: updated.syncWarnings,
      );
      _bumpCompletedSeq(tracked);
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        syncStage: '',
        errorMessage: _isRateLimitMessage('$e') ? null : '$e',
      );
    } finally {
      _loadingSections.removeAll(tracked);
      _syncActiveSectionsState();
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
    if (prev.examRemindersEnabled != next.examRemindersEnabled) {
      await NotificationService.instance.scheduleExamReminders(
        dateSheet: state.snapshot?.dateSheet ?? const [],
        importantMessages: state.resolvedImportantMessages,
        enabled: next.examRemindersEnabled,
      );
    }
    if (prev.stayMode != next.stayMode ||
        prev.isDayScholar != next.isDayScholar) {
      unawaited(FcmTopicService.instance.syncTopics(prefs: next));
    }
    if (state.snapshot != null && _widgetPrefsChanged(prev, next)) {
      unawaited(
        WidgetSyncService.syncSnapshot(
          snapshot: state.snapshot,
          prefs: next,
          messMenu: state.messMenu,
          academicCalendar: state.academicCalendar,
          importantMessages: state.resolvedImportantMessages,
          duoState: state.duoState,
        ),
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

  static String _friendlyLoginError(PortalFailure f) {
    final low = f.message.toLowerCase();
    if (f.code == PortalErrorCode.timeout ||
        low.contains('timed out') ||
        low.contains('webview command')) {
      return 'CUIMS took too long to respond. Please try again.';
    }
    return f.message;
  }

  /// Fetches a live rotating mess meal barcode strictly in memory (never cached/logged).
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode() async {
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    var adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    await _hydrateCookiesIfLive(adapter);
    var res = await adapter.fetchMessBarcode();
    if (res.isErr && _shouldAttemptSilentRelogin(res.failureOrNull, adapter)) {
      final renewed = await _silentReloginOnce(silent: true);
      if (renewed.isOk) {
        adapter = renewed.dataOrNull!;
        res = await adapter.fetchMessBarcode();
      } else {
        return PortalErr(renewed.failureOrNull!);
      }
    }
    if (res.isErr &&
        res.failureOrNull?.code == PortalErrorCode.sessionExpired &&
        _reloginInvalidCredentialsLatched) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.invalidCredentials,
          message: 'Password changed — Sign in again',
        ),
      );
    }
    return res;
  }

  /// Debug-only dataset collector for Sprint 3 offline OCR.
  /// Runs Step 1 -> Step 2 (UID only, NO password submitted) and triggers `lnkupCaptcha`
  /// postbacks to collect [count] samples under `cuims_debug_capture/captcha_samples/`.
  Future<PortalResult<int>> collectCaptchaSamplesDebug({
    required String uid,
    int count = 20,
    void Function(int collected, int total)? onProgress,
  }) async {
    if (!kDebugMode) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.unsupported,
          message: 'Debug builds only.',
        ),
      );
    }
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter = CuimsMohaliAdapter(bundle: bundle);
    state = state.copyWith(
      isSyncing: true,
      syncStage: 'Collecting CAPTCHA samples (0/$count)...',
      syncProgress: 0,
      clearError: true,
    );
    try {
      final res = await adapter.collectCaptchaSamples(
        uid: uid.trim(),
        count: count,
        delay: const Duration(milliseconds: 800),
        onProgress: (done, total) {
          state = state.copyWith(
            syncStage: 'Collecting CAPTCHA samples ($done/$total)...',
            syncProgress: total > 0 ? done / total : 0,
          );
          onProgress?.call(done, total);
        },
      );
      if (res.isErr) {
        state = state.copyWith(
          isSyncing: false,
          syncStage: '',
          errorMessage: res.failureOrNull?.message,
        );
        return PortalErr(res.failureOrNull!);
      }
      final samples = res.dataOrNull!;
      final metaList = <Map<String, dynamic>>[];
      final uniqueHashes = <String>{};

      for (var i = 0; i < samples.length; i++) {
        final bytes = samples[i];
        final name = await _debugCapture.saveCaptchaSample(i + 1, bytes);
        final ext = WebFormsHelper.detectImageExtension(bytes);
        final hash = _fnv1aHex(bytes);
        uniqueHashes.add(hash);

        int? width;
        int? height;
        Map<String, dynamic>? lumaBuckets;
        try {
          final codec = await ui.instantiateImageCodec(bytes);
          final frame = await codec.getNextFrame();
          final img = frame.image;
          width = img.width;
          height = img.height;
          final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
          if (raw != null) {
            final rgba = raw.buffer.asUint8List();
            var bInk = 0;
            var bGap = 0;
            var bGrid = 0;
            var bBg = 0;
            for (var pIdx = 0; pIdx + 3 < rgba.length; pIdx += 4) {
              final luma =
                  0.299 * rgba[pIdx] + 0.587 * rgba[pIdx + 1] + 0.114 * rgba[pIdx + 2];
              if (luma < 40) {
                bInk++;
              } else if (luma < 160) {
                bGap++;
              } else if (luma < 200) {
                bGrid++;
              } else {
                bBg++;
              }
            }
            lumaBuckets = {
              'ink_0_39': bInk,
              'gap_40_159': bGap,
              'grid_160_199': bGrid,
              'bg_200_255': bBg,
            };
          }
          img.dispose();
          codec.dispose();
        } catch (_) {
          // Record raw file metadata even if codec decoding fails.
        }

        metaList.add({
          'file': name ?? 'sample_${i + 1}',
          'format': ext,
          'byteLength': bytes.length,
          'fnv1a': hash,
          if (width != null) 'width': width,
          if (height != null) 'height': height,
          if (lumaBuckets != null) 'lumaBuckets': lumaBuckets,
        });
      }

      await _debugCapture.writeCaptchaSamplesSummary({
        'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
        'note': 'DEBUG ONLY dataset metadata. No passwords, UIDs, or cookies stored.',
        'totalCollected': samples.length,
        'uniqueImages': uniqueHashes.length,
        'samples': metaList,
      });

      state = state.copyWith(isSyncing: false, syncStage: '', syncProgress: 1.0);
      return PortalOk(samples.length);
    } catch (e) {
      state = state.copyWith(isSyncing: false, syncStage: '', errorMessage: '$e');
      return PortalErr(
        PortalFailure(code: PortalErrorCode.networkError, message: '$e'),
      );
    }
  }

  static String _fnv1aHex(List<int> bytes) {
    var hash = 0x811c9dc5;
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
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
    var prefs = _db!.loadPreferences();
    if (prefs.biometricLockEnabled) {
      var deviceSupported = false;
      try {
        deviceSupported = await LocalAuthentication().isDeviceSupported();
      } catch (_) {
        deviceSupported = false;
      }
      if (!deviceSupported) {
        prefs = prefs.copyWith(biometricLockEnabled: false);
        _db!.savePreferences(prefs);
      }
    }
    final restoredSnap = await _db!.loadSnapshot(prefs.portalId);
    _activeAdapter = _createAdapter(prefs.portalId, state.bundle ?? PortalBundle.cuimsDefault());
    state = state.copyWith(
      preferences: prefs,
      snapshot: restoredSnap,
      tasks: await _db!.listTasks(),
      alerts: await _db!.listAlerts(),
      readNoticeIds: _db!.readNoticeIds(),
      savedUid: restoredSnap?.profile.uid ?? state.savedUid,
      messMenu: MessMenuService.tryParseCached(prefs.cachedMessMenuJson),
      campusContacts: CampusContactsService.tryParseCached(
        prefs.cachedCampusContactsJson,
      ),
      clearError: true,
    );
  }

  AppPreferences _recordSyncDiff(
    AcademicSnapshot? previous,
    AcademicSnapshot next,
  ) =>
      _recordSyncDiffForPrefs(state.preferences, previous, next);

  AppPreferences _recordSyncDiffForPrefs(
    AppPreferences prefs,
    AcademicSnapshot? previous,
    AcademicSnapshot next,
  ) {
    if (previous == null ||
        previous.portalId != next.portalId ||
        !isSameStudentUid(previous, next.profile.uid)) {
      return prefs;
    }
    final now = DateTime.now();
    final diff = SyncDiffEngine.computeDiff(
      previous: previous,
      next: next,
      syncTime: now,
    );
    if (diff.isEmpty) return prefs;
    final updated = prefs.copyWith(
      lastSyncChangesJson: diff.map((e) => e.toJson()).toList(),
      lastSyncChangesAtIso: now.toIso8601String(),
    );
    _db?.savePreferences(updated);
    return updated;
  }

  String? _lastLecturePlanError;
  /// Last non-PII diagnostic message returned by `fetchLecturePlanPdf`.
  String? get lastLecturePlanError => _lastLecturePlanError;

  /// Fetches a course's Lecture Plan PDF on-demand (checks temp cache first,
  /// then performs a rate-limited `btnDownloadLP` postback with one-shot silent
  /// OCR re-login on session expiry). Never writes PII to logs.
  Future<Uint8List?> fetchLecturePlanPdf(
    String courseCode,
    String coursePlanUrl,
  ) async {
    _lastLecturePlanError = null;
    final cached = await LecturePlanCache.read(courseCode);
    if (cached != null) return cached;

    final bundle = state.bundle ?? PortalBundle.cuimsDefault();
    final adapter =
        _activeAdapter ?? _createAdapter(state.preferences.portalId, bundle);
    _activeAdapter = adapter;
    if (adapter is! CuimsMohaliAdapter) return null;

    await _hydrateCookiesIfLive(adapter);
    final res = await adapter.fetchLecturePlanPdf(
      courseCode,
      coursePlanUrl: coursePlanUrl,
      onSessionPoisoned: () => _renewAdapterInPlace(adapter),
    );
    if (res.isErr) {
      _lastLecturePlanError = res.failureOrNull?.message;
      return null;
    }
    final bytes = res.dataOrNull!;
    if (!isValidPdfBytes(bytes)) {
      _lastLecturePlanError = 'No lecture plan PDF uploaded for this course yet.';
      return null;
    }
    await LecturePlanCache.write(courseCode, bytes);
    return bytes;
  }

  /// Attaches the real-time Remote Config callback (exposed for tests).
  @visibleForTesting
  void attachRemoteConfigListenerForTest() {
    RemoteConfigService.instance.setUpdateListener(_applyRemoteConfigSnapshot);
  }

  Future<AcademicCalendar?> _loadInitialAcademicCalendar() async {
    try {
      final f = _academicCalendarFile;
      if (f != null && await f.exists()) {
        final parsed = AcademicCalendar.tryParse(await f.readAsString());
        if (parsed != null) return parsed;
      }
    } catch (_) {}
    return _academicCalendarService.loadBundled();
  }

  Future<void> _persistAcademicCalendarCache(Map<String, dynamic> raw) async {
    try {
      final f = _academicCalendarFile;
      if (f != null) {
        await f.writeAsString(jsonEncode(raw), flush: true);
      }
    } catch (_) {}
  }

  /// Applies a freshly fetched or real-time `onConfigUpdated` snapshot
  /// immediately to in-memory state + local cache without any CUIMS sync.
  void _applyRemoteConfigSnapshot(RemoteConfigSnapshot rcSnap) {
    if (!mounted) return;
    final dismissed = RemoteConfigService.instance.dismissedBannerIds;
    var nextPrefs = state.preferences;
    WeeklyMessMenu? nextMess = state.messMenu;
    CampusContactsDirectory? nextContacts = state.campusContacts;
    AcademicCalendar? nextCalendar = state.academicCalendar;
    var prefsDirty = false;
    var widgetDirty = false;

    final rcMenu = RemoteConfigDataResolver.resolveMessMenu(
      remoteConfigRaw: rcSnap.messMenuJson,
    );
    if (rcMenu != null && rcMenu.source == 'remote_config') {
      nextMess = rcMenu.menu;
      nextPrefs = nextPrefs.copyWith(
        cachedMessMenuJson: rcMenu.rawJson,
        messMenuFetchedAtIso: DateTime.now().toIso8601String(),
      );
      prefsDirty = true;
      widgetDirty = true;
    }

    final rcContacts = RemoteConfigDataResolver.resolveCampusContacts(
      remoteConfigRaw: rcSnap.campusContactsJson,
    );
    if (rcContacts != null && rcContacts.source == 'remote_config') {
      nextContacts = rcContacts.directory;
      nextPrefs = nextPrefs.copyWith(
        cachedCampusContactsJson: rcContacts.rawJson,
        campusContactsFetchedAtIso: DateTime.now().toIso8601String(),
      );
      prefsDirty = true;
    }

    final rcCalendar = RemoteConfigDataResolver.resolveAcademicCalendar(
      remoteConfigRaw: rcSnap.academicCalendarJson,
    );
    if (rcCalendar != null &&
        rcCalendar.source == 'remote_config' &&
        rcCalendar.rawJson != null) {
      nextCalendar = rcCalendar.calendar;
      unawaited(_persistAcademicCalendarCache(rcCalendar.rawJson!));
      widgetDirty = true;
    }

    if (prefsDirty) {
      _db?.savePreferences(nextPrefs);
    }

    state = state.copyWith(
      preferences: nextPrefs,
      messMenu: nextMess,
      campusContacts: nextContacts,
      academicCalendar: nextCalendar,
      homeBanner: rcSnap.banner,
      appUpdate: rcSnap.update,
      featureFlags: rcSnap.flags,
      dismissedBannerIds: dismissed,
    );

    if (widgetDirty && state.snapshot != null) {
      unawaited(
        WidgetSyncService.syncSnapshot(
          snapshot: state.snapshot,
          prefs: nextPrefs,
          messMenu: nextMess,
          academicCalendar: nextCalendar,
          importantMessages: state.resolvedImportantMessages,
          duoState: state.duoState,
        ),
      );
    }
  }

  /// Lightweight Remote Config fetch on foreground resume (throttled >= 60s,
  /// strictly zero CUIMS portal sync).
  Future<void> refreshRemoteConfigOnly({bool respectThrottle = true}) async {
    final now = DateTime.now();
    if (respectThrottle &&
        _lastRcResumeFetchAt != null &&
        now.difference(_lastRcResumeFetchAt!) < kRemoteConfigResumeThrottle) {
      return;
    }
    _lastRcResumeFetchAt = now;
    final rcSnap = await RemoteConfigService.instance.fetchAndActivate(
      force: true,
    );
    _applyRemoteConfigSnapshot(rcSnap);
  }

  /// Fetches Firebase Remote Config (`mess_menu_json`, `campus_contacts_json`,
  /// `home_banner_json`, `app_update_json`, `feature_flags_json`) safely.
  Future<void> refreshRemoteConfig({bool force = false}) async {
    _lastRcResumeFetchAt = DateTime.now();
    final rcSnap = await RemoteConfigService.instance.fetchAndActivate(
      force: force,
    );
    _applyRemoteConfigSnapshot(rcSnap);
  }

  Future<void> dismissHomeBanner(String bannerId) async {
    await RemoteConfigService.instance.dismissBanner(bannerId);
    if (!mounted) return;
    state = state.copyWith(
      dismissedBannerIds: {...state.dismissedBannerIds, bannerId.trim()},
    );
  }

  /// Offline-first weekly mess menu loader with unified fallback chain:
  /// `Firebase Remote Config -> Cache / Remote GitHub -> Bundled asset`.
  Future<void> refreshMessMenu({bool forceRefresh = false}) async {
    final prefs = state.preferences;
    final rcMenu = RemoteConfigDataResolver.resolveMessMenu(
      remoteConfigRaw: RemoteConfigService.instance.current.messMenuJson,
      cachedJson: null,
      bundledAssetRaw: '',
    );
    if (rcMenu != null && rcMenu.source == 'remote_config' && mounted) {
      final updated = state.preferences.copyWith(
        cachedMessMenuJson: rcMenu.rawJson,
        messMenuFetchedAtIso: DateTime.now().toIso8601String(),
      );
      _db?.savePreferences(updated);
      state = state.copyWith(preferences: updated, messMenu: rcMenu.menu);
      if (state.snapshot != null) {
        unawaited(
          WidgetSyncService.syncSnapshot(
            snapshot: state.snapshot,
            prefs: state.preferences,
            messMenu: rcMenu.menu,
            academicCalendar: state.academicCalendar,
            importantMessages: state.resolvedImportantMessages,
            duoState: state.duoState,
          ),
        );
      }
      return;
    }

    final res = await _messMenuService.loadMenu(
      cachedJson: prefs.cachedMessMenuJson,
      cachedFetchedAtIso: prefs.messMenuFetchedAtIso,
      forceRefresh: forceRefresh,
    );
    if (res == null || !mounted) return;
    if (res.source == 'remote' && res.rawJson != null) {
      final updated = state.preferences.copyWith(
        cachedMessMenuJson: res.rawJson,
        messMenuFetchedAtIso: res.fetchedAtIso ?? DateTime.now().toIso8601String(),
      );
      _db?.savePreferences(updated);
      state = state.copyWith(preferences: updated, messMenu: res.menu);
    } else {
      state = state.copyWith(messMenu: res.menu);
    }
    if (state.snapshot != null) {
      unawaited(
        WidgetSyncService.syncSnapshot(
          snapshot: state.snapshot,
          prefs: state.preferences,
          messMenu: res.menu,
          academicCalendar: state.academicCalendar,
          importantMessages: state.resolvedImportantMessages,
          duoState: state.duoState,
        ),
      );
    }
  }

  /// Offline-first campus contacts loader with unified fallback chain:
  /// `Firebase Remote Config -> Cache / Remote GitHub -> Bundled asset`.
  Future<void> refreshCampusContacts({bool forceRefresh = false}) async {
    final prefs = state.preferences;
    final rcContacts = RemoteConfigDataResolver.resolveCampusContacts(
      remoteConfigRaw: RemoteConfigService.instance.current.campusContactsJson,
      cachedJson: null,
      bundledAssetRaw: '',
    );
    if (rcContacts != null &&
        rcContacts.source == 'remote_config' &&
        mounted) {
      final updated = state.preferences.copyWith(
        cachedCampusContactsJson: rcContacts.rawJson,
        campusContactsFetchedAtIso: DateTime.now().toIso8601String(),
      );
      _db?.savePreferences(updated);
      state = state.copyWith(
        preferences: updated,
        campusContacts: rcContacts.directory,
      );
      return;
    }

    final res = await _campusContactsService.loadContacts(
      cachedJson: prefs.cachedCampusContactsJson,
      cachedFetchedAtIso: prefs.campusContactsFetchedAtIso,
      forceRefresh: forceRefresh,
    );
    if (res == null || !mounted) return;
    if (res.source == 'remote' && res.rawJson != null) {
      final updated = state.preferences.copyWith(
        cachedCampusContactsJson: res.rawJson,
        campusContactsFetchedAtIso:
            res.fetchedAtIso ?? DateTime.now().toIso8601String(),
      );
      _db?.savePreferences(updated);
      state = state.copyWith(
        preferences: updated,
        campusContacts: res.directory,
      );
    } else {
      state = state.copyWith(campusContacts: res.directory);
    }
  }

  void clearDuoError() => state = state.copyWith(clearDuoError: true);

  String get _activeDuoUid {
    final snapUid = state.snapshot?.profile.uid.trim() ?? '';
    if (snapUid.isNotEmpty) return snapUid;
    return state.savedUid.trim();
  }

  String get defaultDuoNickname {
    final existing = state.duoState.myProfile?.nickname.trim() ?? '';
    if (existing.isNotEmpty) return existing;
    final full = state.snapshot?.profile.name.trim() ?? '';
    if (full.isEmpty) return 'Partner';
    final first = full.split(RegExp(r'\s+')).first;
    return DuoMemberProfile.normalizeNickname(first);
  }

  DuoMemberProfile _buildMyDuoProfile({
    required String userKey,
    String? nicknameOverride,
    bool? shareRoomsOverride,
    DuoSharingPrefs? sharingOverride,
    List<TimetableSlot>? timetableOverride,
  }) {
    final prev = state.duoState.myProfile;
    final nickname = nicknameOverride ?? defaultDuoNickname;
    final sharing = sharingOverride ?? prev?.sharing ?? const DuoSharingPrefs();
    final shareRooms =
        sharing.schedule && (shareRoomsOverride ?? prev?.shareRooms ?? false);
    final slots = sharing.schedule
        ? DuoMemberProfile.slotsFromTimetable(
            timetableOverride ?? state.snapshot?.timetable ?? const [],
            shareRooms: shareRooms,
          )
        : const <DuoSlot>[];
    final snap = state.snapshot;
    final attSummary = (sharing.attendance && snap != null)
        ? DuoAttendanceSummary.fromAttendance(
            snap.attendance,
            riskThreshold: state.preferences.targetAttendance,
          )
        : null;
    final marksSummary = (sharing.marks && snap != null)
        ? DuoMarksSummary.fromAcademicData(
            results: snap.results,
            marks: snap.marks,
          )
        : null;
    final dsSummary = (sharing.datesheet && snap != null)
        ? DuoDatesheetSummary.fromDateSheet(
            snap.dateSheet,
            now: DateTime.now(),
          )
        : null;
    // Keep silent schema defaults (`stayMode: 'H'`, `cutoffMin: null`) so
    // `firestore.rules` and existing `duos/{duoId}` docs remain 100% valid.
    return DuoMemberProfile.build(
      userKey: userKey,
      nickname: nickname,
      stayMode: 'H',
      shareRooms: shareRooms,
      rawSlots: slots,
      cutoffMin: null,
      sharing: sharing,
      attendanceSummary: attSummary,
      marksSummary: marksSummary,
      datesheetSummary: dsSummary,
    );
  }

  void _pushWidgetSnapshotForDuo(DuoLinkState duo) {
    final snap = state.snapshot;
    if (snap == null) return;
    unawaited(
      WidgetSyncService.syncSnapshot(
        snapshot: snap,
        prefs: state.preferences,
        messMenu: state.messMenu,
        academicCalendar: state.academicCalendar,
        importantMessages: state.resolvedImportantMessages,
        duoState: duo,
      ),
    );
  }

  void _handleIncomingPingIfNew(DuoLinkState next) {
    final ping = next.activeIncomingPingAt(DateTime.now());
    if (ping == null) return;
    if (_lastNotifiedPingId == ping.id) return;
    _lastNotifiedPingId = ping.id;
    HapticFeedback.mediumImpact();
    unawaited(
      NotificationService.instance.showDuoPing(
        partnerName: next.partnerProfile?.nickname ?? 'Partner',
        emoji: ping.type.emoji,
        label: ping.type.label,
      ),
    );
  }

  /// Attaches a real-time Firestore listener on the active 1-to-1 Duo doc
  /// strictly while `DuoPage` is mounted (0 background idle reads on Spark Free).
  void startDuoRealtimeWatch() {
    final duoId = state.duoState.duoId;
    final uid = _activeDuoUid;
    if (duoId == null || duoId.isEmpty || uid.isEmpty) {
      stopDuoRealtimeWatch();
      return;
    }
    if (_duoWatchedId == duoId && _duoWatchSub != null) return;
    stopDuoRealtimeWatch();
    final stream = _duoService.watchDuo(duoId);
    if (stream == null) return;
    _duoWatchedId = duoId;
    final userKey = computeUserKey(uid);
    _duoWatchSub = stream.listen(
      (doc) async {
        final next = await _duoService.applyRemoteDocSnapshot(userKey, doc);
        if (!mounted) return;
        state = state.copyWith(duoState: next, clearDuoError: true);
        _handleIncomingPingIfNew(next);
        _pushWidgetSnapshotForDuo(next);
      },
      onError: (_) {},
    );
  }

  void stopDuoRealtimeWatch() {
    _duoWatchSub?.cancel();
    _duoWatchSub = null;
    _duoWatchedId = null;
  }

  /// Syncs Duo Mode v2 state (throttled to 15m reads, hash-gated writes).
  Future<void> syncDuo({
    bool force = false,
    List<TimetableSlot>? timetableOverride,
  }) async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) return;
    final userKey = computeUserKey(uid);
    final myProfile = _buildMyDuoProfile(
      userKey: userKey,
      timetableOverride: timetableOverride,
    );
    try {
      final next = await _duoService.syncDuoState(
        userKey,
        myProfile,
        force: force,
      );
      if (!mounted) return;
      state = state.copyWith(duoState: next, clearDuoError: true);
      _handleIncomingPingIfNew(next);
      _pushWidgetSnapshotForDuo(next);
      if (next.isPaired && _duoWatchedId != next.duoId && _duoWatchSub != null) {
        startDuoRealtimeWatch();
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AppController] syncDuo skipped: $e');
      }
      if (!mounted) return;
      if (force) {
        state = state.copyWith(duoError: 'Could not sync Duo right now.');
      }
    }
  }

  Future<DuoPairingCode?> generateDuoCode({
    required String nickname,
    required bool shareRooms,
  }) async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) {
      state = state.copyWith(duoError: 'Sign in first to create a Duo code.');
      return null;
    }
    final userKey = computeUserKey(uid);
    final profile = _buildMyDuoProfile(
      userKey: userKey,
      nicknameOverride: nickname,
      shareRoomsOverride: shareRooms,
    );
    state = state.copyWith(duoBusy: true, clearDuoError: true);
    try {
      final next = await _duoService.generatePairCode(userKey, profile);
      if (!mounted) return null;
      state = state.copyWith(duoState: next, duoBusy: false);
      return next.validActiveCode;
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(duoBusy: false, duoError: e.toString());
      return null;
    }
  }

  Future<bool> redeemDuoCode({
    required String code,
    required String nickname,
    required bool shareRooms,
  }) async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) {
      state = state.copyWith(duoError: 'Sign in first to pair Duo.');
      return false;
    }
    final userKey = computeUserKey(uid);
    final profile = _buildMyDuoProfile(
      userKey: userKey,
      nicknameOverride: nickname,
      shareRoomsOverride: shareRooms,
    );
    state = state.copyWith(duoBusy: true, clearDuoError: true);
    try {
      final next = await _duoService.redeemPairCode(code, userKey, profile);
      if (!mounted) return false;
      state = state.copyWith(duoState: next, duoBusy: false);
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(duoBusy: false, duoError: e.toString());
      return false;
    }
  }

  Future<void> updateDuoProfile({
    required String nickname,
    required bool shareRooms,
    DuoSharingPrefs? sharing,
  }) async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) return;
    final userKey = computeUserKey(uid);
    final profile = _buildMyDuoProfile(
      userKey: userKey,
      nicknameOverride: nickname,
      shareRoomsOverride: shareRooms,
      sharingOverride: sharing,
    );
    state = state.copyWith(duoBusy: true, clearDuoError: true);
    try {
      final next = await _duoService.updateMyProfile(userKey, profile);
      if (!mounted) return;
      state = state.copyWith(duoState: next, duoBusy: false);
      _pushWidgetSnapshotForDuo(next);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(duoBusy: false, duoError: e.toString());
    }
  }

  Future<bool> sendDuoPing(DuoPingType type) async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) return false;
    final userKey = computeUserKey(uid);
    try {
      final next = await _duoService.sendPing(userKey, type);
      if (!mounted) return false;
      state = state.copyWith(duoState: next, clearDuoError: true);
      HapticFeedback.lightImpact();
      _pushWidgetSnapshotForDuo(next);
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(duoError: e.toString());
      return false;
    }
  }

  Future<void> acknowledgeDuoPing(String pingId) async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) return;
    final userKey = computeUserKey(uid);
    final next = await _duoService.acknowledgePing(userKey, pingId);
    if (!mounted) return;
    state = state.copyWith(duoState: next);
    _pushWidgetSnapshotForDuo(next);
  }

  Future<void> startDuoFocus(int durationSec) async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) return;
    final userKey = computeUserKey(uid);
    final session = DuoFocusSession.start(
      durationSec: durationSec,
      updatedBy: userKey,
      now: DateTime.now(),
    );
    try {
      final next = await _duoService.updateFocusSession(userKey, session);
      if (!mounted) return;
      state = state.copyWith(duoState: next, clearDuoError: true);
      _pushWidgetSnapshotForDuo(next);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(duoError: e.toString());
    }
  }

  Future<void> pauseDuoFocus() async {
    final cur = state.duoState.focusSession;
    final uid = _activeDuoUid;
    if (cur == null || uid.isEmpty) return;
    final userKey = computeUserKey(uid);
    final paused = cur.pause(DateTime.now(), userKey);
    try {
      final next = await _duoService.updateFocusSession(userKey, paused);
      if (!mounted) return;
      state = state.copyWith(duoState: next, clearDuoError: true);
      _pushWidgetSnapshotForDuo(next);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(duoError: e.toString());
    }
  }

  Future<void> resumeDuoFocus() async {
    final cur = state.duoState.focusSession;
    final uid = _activeDuoUid;
    if (cur == null || uid.isEmpty) return;
    final userKey = computeUserKey(uid);
    final resumed = cur.resume(DateTime.now(), userKey);
    try {
      final next = await _duoService.updateFocusSession(userKey, resumed);
      if (!mounted) return;
      state = state.copyWith(duoState: next, clearDuoError: true);
      _pushWidgetSnapshotForDuo(next);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(duoError: e.toString());
    }
  }

  Future<void> endDuoFocus() async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) return;
    final userKey = computeUserKey(uid);
    final idle = DuoFocusSession.idle(updatedBy: userKey);
    try {
      final next = await _duoService.updateFocusSession(userKey, idle);
      if (!mounted) return;
      state = state.copyWith(duoState: next, clearDuoError: true);
      _pushWidgetSnapshotForDuo(next);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(duoError: e.toString());
    }
  }

  Future<bool> unlinkDuo() async {
    final uid = _activeDuoUid;
    if (uid.isEmpty) return false;
    final userKey = computeUserKey(uid);
    state = state.copyWith(duoBusy: true, clearDuoError: true);
    try {
      stopDuoRealtimeWatch();
      final next = await _duoService.unlinkDuo(userKey);
      if (!mounted) return false;
      state = state.copyWith(duoState: next, duoBusy: false);
      _pushWidgetSnapshotForDuo(next);
      return true;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(duoBusy: false, duoError: e.toString());
      return false;
    }
  }

  Future<void> signOut({bool wipeLocalData = false}) async {
    stopDuoRealtimeWatch();
    _lastNotifiedPingId = null;
    _cancelBackgroundQueue();
    completeFirstLoginSetup();
    _resetReloginLatch();
    _lastLecturePlanError = null;
    await _clearPreviousAccountFilesAndDb();
    await _activeAdapter?.logout();
    _activeAdapter = null;
    await _creds.clearCuimsCredentials();
    await _creds.clearSessionCookies();
    await LecturePlanCache.clearAll();
    await NotificationService.instance.cancelAllReminders(
      includeTasks: wipeLocalData,
    );
    await BackgroundSyncService.schedule(0);
    await WidgetSyncService.clearSnapshot();
    // Always wipe ONLY local Duo cache on logout so shared devices never leak
    // or unlink the previous user's cloud Duo.
    await _duoService.clearLocalCacheOnly();
    _lastRefreshByScope.clear();
    if (wipeLocalData) {
      _db?.wipeAll();
      await RemoteConfigService.instance.clearDismissedBanners();
      try {
        if (_academicCalendarFile != null &&
            await _academicCalendarFile!.exists()) {
          await _academicCalendarFile!.delete();
        }
      } catch (_) {}
    }
    final clearedPrefs = wipeLocalData
        ? const AppPreferences()
        : state.preferences.copyWith(
            lastSyncChangesJson: const [],
            lastSyncChangesAtIso: '',
            alertedLowAttendanceSubjects: const {},
            alertedNoticeIds: const {},
            lastAlertedBalanceDue: 0.0,
            hasEstablishedAlertBaseline: false,
          );
    if (!wipeLocalData) {
      _db?.savePreferences(clearedPrefs);
    }
    state = state.copyWith(
      clearSnapshot: true,
      clearError: true,
      syncWarnings: const [],
      isUnlocked: true,
      preferences: clearedPrefs,
      alerts: const [],
      readNoticeIds: const {},
      tasks: wipeLocalData ? const [] : state.tasks,
      savedUid: '',
      clearMessMenu: wipeLocalData,
      clearCampusContacts: wipeLocalData,
      duoState: const DuoLinkState(),
      clearDuoError: true,
      importantMessages: const [],
      dismissedBannerIds:
          wipeLocalData ? const {} : state.dismissedBannerIds,
      sessionResults: const [],
      isScanningAllSessions: false,
      sessionScanProgress: '',
    );
  }

  @override
  void dispose() {
    stopDuoRealtimeWatch();
    RemoteConfigService.instance.setUpdateListener(null);
    RemoteConfigService.instance.disposeRealtimeListener();
    _cancelBackgroundQueue();
    _db?.close();
    super.dispose();
  }
}

final appControllerProvider = StateNotifierProvider<AppController, AppState>(
  (ref) => AppController(),
);

class _StageUpdatingCaptchaSolver implements CaptchaSolver {
  const _StageUpdatingCaptchaSolver({
    required this.delegate,
    required this.onSolving,
  });

  final CaptchaSolver delegate;
  final VoidCallback onSolving;

  @override
  Future<String?> solve(CaptchaChallenge challenge) {
    onSolving();
    return delegate.solve(challenge);
  }
}

/// Headless pure-Dart offline OCR solver used exclusively for one-shot silent
/// session renewal (max 3 attempts, confidence >= 0.72). Returns `null` if OCR
/// cannot meet the threshold so the user is prompted cleanly with zero UI freeze.
class _SilentOcrCaptchaSolver implements CaptchaSolver {
  const _SilentOcrCaptchaSolver();

  static const double _autoSubmitThreshold =
      CuimsCaptchaOcr.defaultAutoSubmitThreshold;
  static const int _maxSilentAttempts = 3;

  @override
  Future<String?> solve(CaptchaChallenge challenge) async {
    if (challenge.attempt > _maxSilentAttempts) return null;
    final result = CuimsCaptchaOcr.solve(challenge.imageBytes);
    if (result.isEmpty || result.text.length < 4) return null;
    if (result.confidence < _autoSubmitThreshold) return null;
    return result.text;
  }
}
