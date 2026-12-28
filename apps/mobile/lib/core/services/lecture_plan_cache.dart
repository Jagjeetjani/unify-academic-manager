import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:portal_engine/portal_engine.dart';

/// Temporary on-device cache for downloaded CUIMS Lecture Plan PDFs.
/// Stored strictly under `<tempDir>/lecture_plans/` and wiped on sign-out / reset.
class LecturePlanCache {
  const LecturePlanCache._();

  static const String _dirName = 'lecture_plans';

  static String _sanitize(String code) {
    final cleaned = code.trim().replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return cleaned.isEmpty ? 'course' : cleaned;
  }

  static Future<Directory> _cacheDir() async {
    final temp = await getTemporaryDirectory();
    return Directory(p.join(temp.path, _dirName));
  }

  static Future<Uint8List?> read(String courseCode) async {
    try {
      final dir = await _cacheDir();
      final file = File(p.join(dir.path, '${_sanitize(courseCode)}.pdf'));
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return isValidPdfBytes(bytes) ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String courseCode, Uint8List bytes) async {
    if (!isValidPdfBytes(bytes)) return;
    try {
      final dir = await _cacheDir();
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final file = File(p.join(dir.path, '${_sanitize(courseCode)}.pdf'));
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      // Non-fatal: caller still holds in-memory PDF bytes.
    }
  }

  static Future<void> clearAll() async {
    try {
      final dir = await _cacheDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore cleanup errors on already-cleared temp directories.
    }
  }
}
