import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// Current semantic app version matching `apps/mobile/pubspec.yaml` (`1.0.0+1`).
const String kUnifyAppVersion = '1.0.0';

/// CI-safe, offline-safe Firebase Spark bootstrapper (`firebase_core` +
/// `firebase_crashlytics` only — zero Analytics, zero Firestore, zero PII).
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static bool _isAvailable = false;
  static bool _initialized = false;

  /// True only when Firebase initialized successfully on a device with valid
  /// native config (`google-services.json` / `GoogleService-Info.plist`).
  static bool get isAvailable => _isAvailable;

  @visibleForTesting
  static void setAvailableForTest(bool available) {
    _isAvailable = available;
    _initialized = true;
  }

  static Future<bool> initialize() async {
    if (_initialized) return _isAvailable;
    _initialized = true;
    try {
      await Firebase.initializeApp();
      _isAvailable = true;

      // Wire Crashlytics global error hooks strictly with zero PII.
      try {
        final crashlytics = FirebaseCrashlytics.instance;
        await crashlytics.setCrashlyticsCollectionEnabled(true);
        FlutterError.onError = (details) {
          crashlytics.recordFlutterFatalError(details);
        };
        PlatformDispatcher.instance.onError = (error, stack) {
          crashlytics.recordError(error, stack, fatal: true);
          return true;
        };
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[FirebaseBootstrap] Crashlytics setup skipped: $e');
        }
      }
    } catch (e) {
      // Missing native config (CI / offline dev / tests) degrades silently.
      _isAvailable = false;
      if (kDebugMode) {
        debugPrint('[FirebaseBootstrap] Firebase unavailable (offline fallback): $e');
      }
    }
    return _isAvailable;
  }
}

/// Zero-PII non-fatal crash/parser reporter.
/// Strictly allows only non-personal metadata keys and never sets a userId.
class CrashReporter {
  const CrashReporter._();

  static const Set<String> allowedMetaKeys = {
    'app_version',
    'stay_mode',
    'portal_screen',
    'parser_stage',
  };

  /// Filters arbitrary metadata down to strictly approved non-PII keys.
  static Map<String, String> sanitizeMeta(Map<String, String>? raw) {
    if (raw == null || raw.isEmpty) return const {};
    final clean = <String, String>{};
    for (final entry in raw.entries) {
      final k = entry.key.trim().toLowerCase();
      if (!allowedMetaKeys.contains(k)) continue;
      final v = entry.value.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (v.isEmpty) continue;
      clean[k] = v.length > 64 ? v.substring(0, 64) : v;
    }
    return clean;
  }

  static Future<void> recordNonFatal(
    Object error,
    StackTrace? stack, {
    required String contextTag,
    Map<String, String>? safeMeta,
  }) async {
    if (!FirebaseBootstrap.isAvailable) return;
    try {
      final crashlytics = FirebaseCrashlytics.instance;
      final tag = contextTag.replaceAll(RegExp(r'\s+'), '_').trim();
      await crashlytics.setCustomKey(
        'context_tag',
        tag.length > 64 ? tag.substring(0, 64) : tag,
      );
      await crashlytics.setCustomKey('app_version', kUnifyAppVersion);
      final filtered = sanitizeMeta(safeMeta);
      for (final e in filtered.entries) {
        await crashlytics.setCustomKey(e.key, e.value);
      }
      await crashlytics.recordError(
        error,
        stack ?? StackTrace.current,
        reason: tag,
        fatal: false,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[CrashReporter] recordNonFatal skipped: $e');
      }
    }
  }
}
