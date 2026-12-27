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

  Future<Directory?> ensureSubDir(String subDirName) async {
    final root = await _ensureDir();
    if (root == null) return null;
    final sub = Directory(p.join(root.path, p.basename(subDirName)));
    if (!await sub.exists()) {
      await sub.create(recursive: true);
    }
    return sub;
  }

  /// Clears previous session captures before starting a fresh live login.
  Future<void> resetSession() async {
    if (!kDebugMode) return;
    _entries.clear();
    final dir = await _ensureDir();
    if (dir == null) return;
    try {
      await for (final entity in dir.list()) {
        // Preserve collected CAPTCHA dataset across login attempts.
        if (p.basename(entity.path) == 'captcha_samples') continue;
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
    Map<String, dynamic>? httpTrace,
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
        if (httpTrace != null) 'httpTrace': httpTrace,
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
    Map<String, dynamic>? httpTrace,
  }) async {
    if (!kDebugMode) return;
    try {
      final dir = await _ensureDir();
      if (dir == null) return;
      final ext = WebFormsHelper.detectImageExtension(bytes);
      final base = p.basenameWithoutExtension(p.basename(fileName));
      final safeName = ext == 'bin' ? p.basename(fileName) : '$base.$ext';
      await File(p.join(dir.path, safeName)).writeAsBytes(bytes, flush: true);
      _entries[safeName] = {
        'type': 'captcha',
        'format': ext,
        'finalUrl': finalUri.toString(),
        'byteLength': bytes.length,
        if (succeeded != null) 'captchaSucceeded': succeeded,
        if (httpTrace != null) 'httpTrace': httpTrace,
        'capturedAtUtc': DateTime.now().toUtc().toIso8601String(),
      };
    } catch (e) {
      debugPrint('[DebugCapture] saveCaptcha($fileName) failed: $e');
    }
  }

  /// Writes a raw CAPTCHA sample image inside `cuims_debug_capture/captcha_samples/`.
  Future<String?> saveCaptchaSample(
    int index,
    Uint8List bytes,
  ) async {
    if (!kDebugMode) return null;
    try {
      final sub = await ensureSubDir('captcha_samples');
      if (sub == null) return null;
      final ext = WebFormsHelper.detectImageExtension(bytes);
      final name =
          'captcha_sample_${index.toString().padLeft(2, '0')}.${ext == 'bin' ? 'jpg' : ext}';
      await File(p.join(sub.path, name)).writeAsBytes(bytes, flush: true);
      return name;
    } catch (e) {
      debugPrint('[DebugCapture] saveCaptchaSample($index) failed: $e');
      return null;
    }
  }

  Future<void> writeCaptchaSamplesSummary(Map<String, dynamic> summary) async {
    if (!kDebugMode) return;
    try {
      final sub = await ensureSubDir('captcha_samples');
      if (sub == null) return;
      final jsonText = const JsonEncoder.withIndent('  ').convert(summary);
      await File(p.join(sub.path, 'captcha_samples_summary.json'))
          .writeAsString(jsonText, flush: true);
    } catch (e) {
      debugPrint('[DebugCapture] writeCaptchaSamplesSummary failed: $e');
    }
  }

  @override
  Future<void> updateMeta(String key, Map<String, dynamic> patch) async {
    if (!kDebugMode) return;
    final targetKey = _entries.containsKey(key)
        ? key
        : _entries.keys.firstWhere(
            (k) => p.basenameWithoutExtension(k) == p.basenameWithoutExtension(key),
            orElse: () => key,
          );
    final existing = Map<String, dynamic>.from(_entries[targetKey] ?? const {});
    existing.addAll(patch);
    existing['updatedAtUtc'] = DateTime.now().toUtc().toIso8601String();
    _entries[targetKey] = existing;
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
