import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:portal_engine/portal_engine.dart';

/// Persists `List<SessionResultEntry>` on-device outside SQLite inside
/// `.unify_session_results.json` (zero schema migration, zero cloud writes).
/// Wiped cleanly on logout / account switch so shared phones never leak data.
class SessionResultsCache {
  SessionResultsCache({String? filePath})
      : _file = filePath != null ? File(filePath) : null;

  static const String fileName = '.unify_session_results.json';

  File? _file;

  void attachDocumentsDirectory(String dirPath) {
    _file = File(p.join(dirPath, fileName));
  }

  File? get file => _file;

  static String entryKey(SessionResultEntry e) {
    final s = e.session.trim().toLowerCase();
    final c = e.category.trim().toLowerCase();
    final semNum = RegExp(r'\d+').firstMatch(e.semester)?.group(0) ??
        e.semester.trim().toLowerCase();
    return '$s|$c|$semNum';
  }

  /// Merges [incoming] entries into [existing], replacing stale records for
  /// the exact same `(session, category, semester)` while preserving all other
  /// cached sessions.
  static List<SessionResultEntry> mergeLists(
    List<SessionResultEntry> existing,
    List<SessionResultEntry> incoming,
  ) {
    final byKey = <String, SessionResultEntry>{};
    for (final e in existing) {
      byKey[entryKey(e)] = e;
    }
    for (final e in incoming) {
      byKey[entryKey(e)] = e;
    }
    final out = byKey.values.toList();
    out.sort((a, b) {
      final ka = ResultGradeCalculator.sessionSortKey(a.session);
      final kb = ResultGradeCalculator.sessionSortKey(b.session);
      if (ka != kb) return kb.compareTo(ka);
      if (a.isRegular != b.isRegular) return a.isRegular ? -1 : 1;
      final na =
          int.tryParse(RegExp(r'\d+').firstMatch(a.semester)?.group(0) ?? '') ??
              0;
      final nb =
          int.tryParse(RegExp(r'\d+').firstMatch(b.semester)?.group(0) ?? '') ??
              0;
      return nb.compareTo(na);
    });
    return out;
  }

  Future<List<SessionResultEntry>> load() async {
    final f = _file;
    if (f == null || !await f.exists()) return const [];
    try {
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      final list = decoded is Map<String, dynamic>
          ? (decoded['entries'] as List<dynamic>? ?? const [])
          : (decoded is List<dynamic> ? decoded : const []);
      return list
          .whereType<Map<String, dynamic>>()
          .map(SessionResultEntry.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<SessionResultEntry> entries) async {
    final f = _file;
    if (f == null) return;
    try {
      final payload = jsonEncode({
        'version': 1,
        'entries': entries.map((e) => e.toJson()).toList(),
      });
      await f.writeAsString(payload, flush: true);
    } catch (_) {}
  }

  Future<List<SessionResultEntry>> mergeAndSave(
    List<SessionResultEntry> existing,
    List<SessionResultEntry> incoming,
  ) async {
    final merged = mergeLists(existing, incoming);
    await save(merged);
    return merged;
  }

  Future<void> clear() async {
    final f = _file;
    if (f == null) return;
    try {
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }
}
