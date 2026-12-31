import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../features/contacts/campus_contacts_models.dart';
import '../../features/mess/mess_menu_models.dart';
import 'academic_calendar_engine.dart';
import 'firebase_bootstrap.dart';

class HomeBannerConfig {
  const HomeBannerConfig({
    this.id = '',
    this.title = '',
    this.body = '',
    this.route = '',
    this.tone = 'info',
    this.dismissible = true,
  });

  final String id;
  final String title;
  final String body;
  final String route;
  final String tone; // info | warning | urgent | success
  final bool dismissible;

  bool get isActive =>
      id.trim().isNotEmpty &&
      (title.trim().isNotEmpty || body.trim().isNotEmpty);

  static HomeBannerConfig tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const HomeBannerConfig();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return const HomeBannerConfig();
      return HomeBannerConfig(
        id: decoded['id']?.toString().trim() ?? '',
        title: decoded['title']?.toString().trim() ?? '',
        body: decoded['body']?.toString().trim() ?? '',
        route: decoded['route']?.toString().trim() ?? '',
        tone: decoded['tone']?.toString().trim().toLowerCase() ?? 'info',
        dismissible: decoded['dismissible'] is bool
            ? decoded['dismissible'] as bool
            : true,
      );
    } catch (_) {
      return const HomeBannerConfig();
    }
  }
}

class AppUpdateConfig {
  const AppUpdateConfig({
    this.latestVersion = kUnifyAppVersion,
    this.minSupportedVersion = kUnifyAppVersion,
    this.updateUrl = '',
    this.notes = '',
  });

  final String latestVersion;
  final String minSupportedVersion;
  final String updateUrl;
  final String notes;

  static int compareSemver(String a, String b) {
    List<int> parts(String v) {
      final core = v.trim().replaceFirst(RegExp(r'^v', caseSensitive: false), '').split('+').first.split('-').first;
      return core
          .split('.')
          .map((seg) => int.tryParse(seg.trim()) ?? 0)
          .toList();
    }

    final pa = parts(a);
    final pb = parts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  bool hasOptionalUpdate({String currentVersion = kUnifyAppVersion}) =>
      latestVersion.trim().isNotEmpty &&
      compareSemver(latestVersion, currentVersion) > 0;

  bool requiresForceUpdate({String currentVersion = kUnifyAppVersion}) =>
      minSupportedVersion.trim().isNotEmpty &&
      compareSemver(currentVersion, minSupportedVersion) < 0;

  static AppUpdateConfig tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const AppUpdateConfig();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return const AppUpdateConfig();
      return AppUpdateConfig(
        latestVersion: decoded['latestVersion']?.toString().trim() ?? kUnifyAppVersion,
        minSupportedVersion:
            decoded['minSupportedVersion']?.toString().trim() ?? kUnifyAppVersion,
        updateUrl: decoded['updateUrl']?.toString().trim() ?? '',
        notes: decoded['notes']?.toString().trim() ?? '',
      );
    } catch (_) {
      return const AppUpdateConfig();
    }
  }
}

class FeatureFlagsConfig {
  const FeatureFlagsConfig({
    this.maintenanceMode = false,
    this.adsEnabled = false,
    this.duoEnabled = true,
    this.wrappedEnabled = true,
  });

  final bool maintenanceMode;
  final bool adsEnabled;
  final bool duoEnabled;
  final bool wrappedEnabled;

  static FeatureFlagsConfig tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const FeatureFlagsConfig();
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return const FeatureFlagsConfig();
      return FeatureFlagsConfig(
        maintenanceMode: decoded['maintenanceMode'] == true,
        adsEnabled: decoded['adsEnabled'] == true,
        duoEnabled:
            decoded['duoEnabled'] is bool ? decoded['duoEnabled'] as bool : true,
        wrappedEnabled: decoded['wrappedEnabled'] is bool
            ? decoded['wrappedEnabled'] as bool
            : true,
      );
    } catch (_) {
      return const FeatureFlagsConfig();
    }
  }
}

class RemoteConfigSnapshot {
  const RemoteConfigSnapshot({
    this.messMenuJson = '',
    this.campusContactsJson = '',
    this.academicCalendarJson = '',
    this.banner = const HomeBannerConfig(),
    this.update = const AppUpdateConfig(),
    this.flags = const FeatureFlagsConfig(),
  });

  final String messMenuJson;
  final String campusContactsJson;
  final String academicCalendarJson;
  final HomeBannerConfig banner;
  final AppUpdateConfig update;
  final FeatureFlagsConfig flags;
}

class ResolvedMessFeed {
  const ResolvedMessFeed({
    required this.menu,
    required this.source,
    this.rawJson,
  });

  final WeeklyMessMenu menu;
  /// One of `'remote_config'`, `'cache'`, or `'bundled'`.
  final String source;
  final Map<String, dynamic>? rawJson;
}

class ResolvedContactsFeed {
  const ResolvedContactsFeed({
    required this.directory,
    required this.source,
    this.rawJson,
  });

  final CampusContactsDirectory directory;
  /// One of `'remote_config'`, `'cache'`, or `'bundled'`.
  final String source;
  final Map<String, dynamic>? rawJson;
}

class ResolvedAcademicCalendarFeed {
  const ResolvedAcademicCalendarFeed({
    required this.calendar,
    required this.source,
    this.rawJson,
  });

  final AcademicCalendar calendar;
  /// One of `'remote_config'`, `'cache'`, or `'bundled'`.
  final String source;
  final Map<String, dynamic>? rawJson;
}

/// Pure-Dart unified fallback resolver:
/// `1. Firebase Remote Config -> 2. Cached JSON -> 3. Bundled asset`.
class RemoteConfigDataResolver {
  const RemoteConfigDataResolver._();

  static ResolvedMessFeed? resolveMessMenu({
    String remoteConfigRaw = '',
    Map<String, dynamic>? cachedJson,
    String bundledAssetRaw = '',
  }) {
    final fromRc = _parseMapString(remoteConfigRaw);
    if (fromRc != null) {
      try {
        final menu = WeeklyMessMenu.fromJson(fromRc);
        if (menu.isValid) {
          return ResolvedMessFeed(
            menu: menu,
            source: 'remote_config',
            rawJson: fromRc,
          );
        }
      } catch (_) {}
    }
    if (cachedJson != null && cachedJson.isNotEmpty) {
      try {
        final menu = WeeklyMessMenu.fromJson(cachedJson);
        if (menu.isValid) {
          return ResolvedMessFeed(menu: menu, source: 'cache');
        }
      } catch (_) {}
    }
    final fromBundled = _parseMapString(bundledAssetRaw);
    if (fromBundled != null) {
      try {
        final menu = WeeklyMessMenu.fromJson(fromBundled);
        if (menu.isValid) {
          return ResolvedMessFeed(menu: menu, source: 'bundled');
        }
      } catch (_) {}
    }
    return null;
  }

  static ResolvedContactsFeed? resolveCampusContacts({
    String remoteConfigRaw = '',
    Map<String, dynamic>? cachedJson,
    String bundledAssetRaw = '',
  }) {
    final fromRc = _parseMapString(remoteConfigRaw);
    if (fromRc != null) {
      try {
        final dir = CampusContactsDirectory.fromJson(fromRc);
        if (dir.isValid) {
          return ResolvedContactsFeed(
            directory: dir,
            source: 'remote_config',
            rawJson: fromRc,
          );
        }
      } catch (_) {}
    }
    if (cachedJson != null && cachedJson.isNotEmpty) {
      try {
        final dir = CampusContactsDirectory.fromJson(cachedJson);
        if (dir.isValid) {
          return ResolvedContactsFeed(directory: dir, source: 'cache');
        }
      } catch (_) {}
    }
    final fromBundled = _parseMapString(bundledAssetRaw);
    if (fromBundled != null) {
      try {
        final dir = CampusContactsDirectory.fromJson(fromBundled);
        if (dir.isValid) {
          return ResolvedContactsFeed(directory: dir, source: 'bundled');
        }
      } catch (_) {}
    }
    return null;
  }

  static ResolvedAcademicCalendarFeed? resolveAcademicCalendar({
    String remoteConfigRaw = '',
    Map<String, dynamic>? cachedJson,
    String bundledAssetRaw = '',
  }) {
    final fromRc = _parseMapString(remoteConfigRaw);
    if (fromRc != null) {
      try {
        final cal = AcademicCalendar.fromJson(fromRc);
        if (cal.isValid) {
          return ResolvedAcademicCalendarFeed(
            calendar: cal,
            source: 'remote_config',
            rawJson: fromRc,
          );
        }
      } catch (_) {}
    }
    if (cachedJson != null && cachedJson.isNotEmpty) {
      try {
        final cal = AcademicCalendar.fromJson(cachedJson);
        if (cal.isValid) {
          return ResolvedAcademicCalendarFeed(
            calendar: cal,
            source: 'cache',
          );
        }
      } catch (_) {}
    }
    final fromBundled = _parseMapString(bundledAssetRaw);
    if (fromBundled != null) {
      try {
        final cal = AcademicCalendar.fromJson(fromBundled);
        if (cal.isValid) {
          return ResolvedAcademicCalendarFeed(
            calendar: cal,
            source: 'bundled',
          );
        }
      } catch (_) {}
    }
    return null;
  }

  static Map<String, dynamic>? _parseMapString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return Map<String, dynamic>.from(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
      }
    } catch (_) {}
    return null;
  }
}

typedef RemoteConfigUpdateListener = void Function(RemoteConfigSnapshot snapshot);

/// Manages Firebase Remote Config fetching, real-time `onConfigUpdated` updates,
/// defaults, and dismissed banner IDs.
class RemoteConfigService {
  RemoteConfigService._();
  static final RemoteConfigService instance = RemoteConfigService._();

  static const String keyMessMenu = 'mess_menu_json';
  static const String keyCampusContacts = 'campus_contacts_json';
  static const String keyAcademicCalendar = 'academic_calendar_json';
  static const String keyHomeBanner = 'home_banner_json';
  static const String keyAppUpdate = 'app_update_json';
  static const String keyFeatureFlags = 'feature_flags_json';

  static const Duration fetchTimeout = Duration(seconds: 10);
  static Duration get defaultMinFetchInterval =>
      kDebugMode ? const Duration(minutes: 5) : const Duration(hours: 1);

  RemoteConfigSnapshot _current = const RemoteConfigSnapshot();
  Set<String> _dismissedBannerIds = {};
  File? _dismissedFile;
  bool _dismissedLoaded = false;
  StreamSubscription<RemoteConfigUpdate>? _updateSub;
  RemoteConfigUpdateListener? _updateListener;

  RemoteConfigSnapshot get current => _current;
  Set<String> get dismissedBannerIds => Set.unmodifiable(_dismissedBannerIds);

  /// Registers the active listener notified immediately on every Remote Config
  /// fetch or real-time `onConfigUpdated` push.
  void setUpdateListener(RemoteConfigUpdateListener? listener) {
    _updateListener = listener;
  }

  RemoteConfigSnapshot _readSnapshot(FirebaseRemoteConfig rc) =>
      RemoteConfigSnapshot(
        messMenuJson: rc.getString(keyMessMenu),
        campusContactsJson: rc.getString(keyCampusContacts),
        academicCalendarJson: rc.getString(keyAcademicCalendar),
        banner: HomeBannerConfig.tryParse(rc.getString(keyHomeBanner)),
        update: AppUpdateConfig.tryParse(rc.getString(keyAppUpdate)),
        flags: FeatureFlagsConfig.tryParse(rc.getString(keyFeatureFlags)),
      );

  /// Starts listening to Firebase Remote Config real-time updates (Spark Free Plan).
  /// Safely no-ops when Firebase is unavailable and guards flaky networks.
  void startRealtimeListener() {
    if (_updateSub != null || !FirebaseBootstrap.isAvailable) return;
    try {
      final rc = FirebaseRemoteConfig.instance;
      _updateSub = rc.onConfigUpdated.listen(
        (RemoteConfigUpdate event) async {
          try {
            await rc.activate();
            _current = _readSnapshot(rc);
            _updateListener?.call(_current);
          } catch (e) {
            if (kDebugMode) {
              debugPrint(
                '[RemoteConfigService] real-time activate skipped: $e',
              );
            }
          }
        },
        onError: (Object error) {
          if (kDebugMode) {
            debugPrint(
              '[RemoteConfigService] onConfigUpdated stream error: $error',
            );
          }
        },
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[RemoteConfigService] onConfigUpdated subscribe skipped: $e',
        );
      }
    }
  }

  void disposeRealtimeListener() {
    _updateSub?.cancel();
    _updateSub = null;
  }

  /// Injects a simulated real-time config push strictly for unit/widget tests.
  @visibleForTesting
  void emitRealtimeSnapshotForTest(RemoteConfigSnapshot snapshot) {
    _current = snapshot;
    _updateListener?.call(snapshot);
  }

  Future<void> _ensureDismissedFile() async {
    if (_dismissedLoaded) return;
    _dismissedLoaded = true;
    try {
      final dir = await getApplicationDocumentsDirectory();
      _dismissedFile = File(p.join(dir.path, '.unify_dismissed_banners.json'));
      if (await _dismissedFile!.exists()) {
        final decoded = jsonDecode(await _dismissedFile!.readAsString());
        if (decoded is List) {
          _dismissedBannerIds = decoded
              .map((e) => e.toString().trim())
              .where((s) => s.isNotEmpty)
              .toSet();
        }
      }
    } catch (_) {}
  }

  Future<Set<String>> loadDismissedBannerIds() async {
    await _ensureDismissedFile();
    return Set.unmodifiable(_dismissedBannerIds);
  }

  Future<void> dismissBanner(String bannerId) async {
    final clean = bannerId.trim();
    if (clean.isEmpty) return;
    await _ensureDismissedFile();
    _dismissedBannerIds.add(clean);
    try {
      await _dismissedFile?.writeAsString(
        jsonEncode(_dismissedBannerIds.toList()),
        flush: true,
      );
    } catch (_) {}
  }

  Future<void> clearDismissedBanners() async {
    _dismissedBannerIds.clear();
    try {
      if (_dismissedFile != null && await _dismissedFile!.exists()) {
        await _dismissedFile!.delete();
      }
    } catch (_) {}
  }

  Future<RemoteConfigSnapshot> fetchAndActivate({bool force = false}) async {
    await _ensureDismissedFile();
    if (!FirebaseBootstrap.isAvailable) return _current;
    try {
      final rc = FirebaseRemoteConfig.instance;
      await rc.setDefaults(const {
        keyMessMenu: '',
        keyCampusContacts: '',
        keyAcademicCalendar: '',
        keyHomeBanner:
            '{"id":"","title":"","body":"","route":"","tone":"info","dismissible":true}',
        keyAppUpdate:
            '{"latestVersion":"$kUnifyAppVersion","minSupportedVersion":"$kUnifyAppVersion","updateUrl":"","notes":""}',
        keyFeatureFlags:
            '{"maintenanceMode":false,"adsEnabled":false,"duoEnabled":true,"wrappedEnabled":true}',
      });
      await rc.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: fetchTimeout,
          minimumFetchInterval: force ? Duration.zero : defaultMinFetchInterval,
        ),
      );
      await rc.fetchAndActivate();
      if (force) {
        await rc.setConfigSettings(
          RemoteConfigSettings(
            fetchTimeout: fetchTimeout,
            minimumFetchInterval: defaultMinFetchInterval,
          ),
        );
      }
      _current = _readSnapshot(rc);
      _updateListener?.call(_current);
      startRealtimeListener();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[RemoteConfigService] fetch skipped (fallback kept): $e');
      }
    }
    return _current;
  }
}
