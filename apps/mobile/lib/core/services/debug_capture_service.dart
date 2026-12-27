import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:portal_engine/portal_engine.dart';

/// Strictly debug-only CUIMS HTML & CAPTCHA diagnostic capture sink.
/// Saves raw responses and `summary.json` into `<cache>/cuims_debug_capture/`.
/// ZERO capture logic runs in profile or release builds (`kDebugMode` gate).
/// Never stores passwords or cookie headers.
class DebugCaptureService implements CuimsDebugCaptureSink {
  DebugCaptureService();

  static const String folderName = 'cuims_debug_capture';
  final Map<String, Map<String, dynamic>> _entries = {};
  Directory? _dir;

  Future<Directory?> _ensureDir() async {
    if (!kDebugMode) return null;
    if (_dir != null) return _dir;
    final cache = await getTemporaryDirectory();
    final dir = Directory(p.join(cache.path, folderName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _dir = dir;
    return dir;
  }

  /// Clears previous session captures before starting a fresh live login.
  Future<void> resetSession() async {
    if (!kDebugMode) return;
    _entries.clear();
    final dir = await _ensureDir();
    if (dir == null) return;
    try {
      await for (final entity in dir.list()) {
        await entity.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('[DebugCapture] resetSession failed: $e');
    }
  }

  @override
  Future<void> saveHtml(
    String fileName, {
    required int statusCode,
    required Uri finalUri,
    required String html,
    int? parsedCount,
    String? warning,
  }) async {
    if (!kDebugMode) return;
    try {
      final dir = await _ensureDir();
      if (dir == null) return;
      final safeName = p.basename(fileName);
      final bytes = utf8.encode(html);
      await File(p.join(dir.path, safeName)).writeAsBytes(bytes, flush: true);
      _entries[safeName] = {
        'type': 'html',
        'statusCode': statusCode,
        'finalUrl': finalUri.toString(),
        'byteLength': bytes.length,
        if (parsedCount != null) 'parsedCount': parsedCount,
        if (warning != null && warning.isNotEmpty) 'warning': warning,
        'capturedAtUtc': DateTime.now().toUtc().toIso8601String(),
      };
    } catch (e) {
      debugPrint('[DebugCapture] saveHtml($fileName) failed: $e');
    }
  }

  @override
  Future<void> saveCaptcha(
    String fileName,
    Uint8List bytes, {
    required Uri finalUri,
    bool? succeeded,
  }) async {
    if (!kDebugMode) return;
    try {
      final dir = await _ensureDir();
      if (dir == null) return;
      final safeName = p.basename(fileName);
      await File(p.join(dir.path, safeName)).writeAsBytes(bytes, flush: true);
      _entries[safeName] = {
        'type': 'captcha',
        'finalUrl': finalUri.toString(),
        'byteLength': bytes.length,
        if (succeeded != null) 'captchaSucceeded': succeeded,
        'capturedAtUtc': DateTime.now().toUtc().toIso8601String(),
      };
    } catch (e) {
      debugPrint('[DebugCapture] saveCaptcha($fileName) failed: $e');
    }
  }

  @override
  Future<void> updateMeta(String key, Map<String, dynamic> patch) async {
    if (!kDebugMode) return;
    final existing = Map<String, dynamic>.from(_entries[key] ?? const {});
    existing.addAll(patch);
    existing['updatedAtUtc'] = DateTime.now().toUtc().toIso8601String();
    _entries[key] = existing;
  }

  @override
  Future<void> flushSummary() async {
    if (!kDebugMode) return;
    try {
      final dir = await _ensureDir();
      if (dir == null) return;
      final payload = const JsonEncoder.withIndent('  ').convert({
        'generatedAtUtc': DateTime.now().toUtc().toIso8601String(),
        'note': 'DEBUG ONLY diagnostic capture. Passwords and cookies are never stored.',
        'entries': _entries,
      });
      final tmp = File(p.join(dir.path, 'summary.json.tmp'));
      final dest = File(p.join(dir.path, 'summary.json'));
      await tmp.writeAsString(payload, flush: true);
      await tmp.rename(dest.path);
    } catch (e) {
      debugPrint('[DebugCapture] flushSummary failed: $e');
    }
  }
}
