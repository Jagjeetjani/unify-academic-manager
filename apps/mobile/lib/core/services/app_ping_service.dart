import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'firebase_bootstrap.dart';

typedef AppPingWriter = Future<void> Function(
  String installId,
  Map<String, Object> payload,
);

/// Anonymous daily install heartbeat (max 1 Firestore write/device/day, zero PII).
/// Persists a random UUID + `lastPingDate` in `.unify_ping_state.json` outside SQLite.
class AppPingService {
  AppPingService({
    File? stateFile,
    AppPingWriter? writer,
    bool Function()? isCloudAvailable,
    String Function()? platformResolver,
    String appVersion = kUnifyAppVersion,
  })  : _stateFile = stateFile,
        _writer = writer,
        _isCloudAvailable =
            isCloudAvailable ?? (() => FirebaseBootstrap.isAvailable),
        _platformResolver = platformResolver ?? _defaultPlatform,
        _appVersion = appVersion;

  static final AppPingService instance = AppPingService();
  static const String stateFileName = '.unify_ping_state.json';

  File? _stateFile;
  final AppPingWriter? _writer;
  final bool Function() _isCloudAvailable;
  final String Function() _platformResolver;
  final String _appVersion;

  static String _defaultPlatform() {
    if (kIsWeb) return 'android';
    return Platform.isIOS ? 'ios' : 'android';
  }

  static String formatDateYmd(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Generates a random anonymous RFC-4122 v4 UUID (zero student identifiers).
  static String generateAnonymousInstallId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final s = bytes.map(hex).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20, 32)}';
  }

  Future<File?> _resolveFile() async {
    if (_stateFile != null) return _stateFile;
    try {
      final dir = await getApplicationDocumentsDirectory();
      _stateFile = File(p.join(dir.path, stateFileName));
      return _stateFile;
    } catch (_) {
      return null;
    }
  }

  /// Sends at most 1 anonymous heartbeat per calendar day.
  /// Returns `true` if a write occurred, `false` if skipped/throttled/failed.
  Future<bool> pingIfNeeded({DateTime? nowOverride}) async {
    if (!_isCloudAvailable()) return false;
    final platform = _platformResolver().toLowerCase();
    if (platform != 'android' && platform != 'ios') return false;

    final today = formatDateYmd(nowOverride ?? DateTime.now());
    final file = await _resolveFile();

    var installId = '';
    var lastPingDate = '';
    if (file != null && await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          installId = decoded['installId']?.toString().trim() ?? '';
          lastPingDate = decoded['lastPingDate']?.toString().trim() ?? '';
        }
      } catch (_) {}
    }

    if (installId.length < 16 || installId.length > 64) {
      installId = generateAnonymousInstallId();
    }
    if (lastPingDate == today) {
      return false;
    }

    final cleanVersion = _appVersion.trim().isEmpty
        ? '1.0.0'
        : (_appVersion.trim().length > 24
            ? _appVersion.trim().substring(0, 24)
            : _appVersion.trim());

    final payload = <String, Object>{
      'lastSeenDate': today,
      'platform': platform,
      'appVersion': cleanVersion,
      'updatedAt': _writer != null
          ? DateTime.now().toUtc().toIso8601String()
          : FieldValue.serverTimestamp(),
    };

    try {
      if (_writer != null) {
        await _writer(installId, payload);
      } else {
        await FirebaseFirestore.instance
            .collection('app_pings')
            .doc(installId)
            .set(payload, SetOptions(merge: true));
      }
      if (file != null) {
        await file.writeAsString(
          jsonEncode({'installId': installId, 'lastPingDate': today}),
          flush: true,
        );
      }
      return true;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AppPingService] heartbeat skipped: $e');
      }
      return false;
    }
  }
}
