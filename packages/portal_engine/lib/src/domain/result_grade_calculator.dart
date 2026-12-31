import '../models/academic_models.dart';

/// Pure-Dart calculator for CUIMS Session-mode results (`Est. SGPA` / `Est. CGPA`)
/// and admission-year-aware session filtering.
///
/// Uses CUIMS's letter-grade mapping for newly declared Session results:
/// `A+` = 10, `A` = 9, `B+` = 8, `B` = 7, `C+` = 6, `C` = 5, `D` = 4,
/// `F` / `E` = 0; skips non-credit, `Qualified`, `Pass`, `S`, and blank grades.
class ResultGradeCalculator {
  const ResultGradeCalculator._();

  static const Map<String, double> sessionGradePoints = {
    'A+': 10.0,
    'A': 9.0,
    'B+': 8.0,
    'B': 7.0,
    'C+': 6.0,
    'C': 5.0,
    'D': 4.0,
    'F': 0.0,
    'E': 0.0,
  };

  static const Set<String> _nonGpaGrades = {
    'QUALIFIED',
    'QUAL',
    'PASS',
    'P',
    'Q',
    'S',
    'SATISFACTORY',
    'US',
    'UNSATISFACTORY',
    'NA',
    'N/A',
    '-',
    '--',
    '',
  };

  static bool isNonGpaGrade(String rawGrade) {
    final g = rawGrade.trim().toUpperCase();
    return _nonGpaGrades.contains(g) || g.startsWith('QUAL');
  }

  /// Returns grade points for [rawGrade], or `null` if the grade should be
  /// excluded from SGPA/CGPA weighting.
  static double? pointsForGrade(String rawGrade) {
    final g = rawGrade.trim().toUpperCase();
    if (isNonGpaGrade(g)) return null;
    return sessionGradePoints[g];
  }

  /// Returns `(weightedSum, totalGpaCredits)` across GPA-eligible subjects.
  static ({double weighted, double credits}) weightedTotals(
    List<SubjectGrade> subjects,
  ) {
    var weighted = 0.0;
    var credits = 0.0;
    for (final s in subjects) {
      if (s.credits <= 0) continue;
      final pts = pointsForGrade(s.grade);
      if (pts == null) continue;
      weighted += pts * s.credits;
      credits += s.credits;
    }
    return (weighted: weighted, credits: credits);
  }

  /// Computes `Est. SGPA` rounded to 2 decimal places, or `null` when no
  /// credit-bearing GPA subjects exist.
  static double? estimateSgpa(List<SubjectGrade> subjects) {
    final totals = weightedTotals(subjects);
    if (totals.credits <= 0) return null;
    return ((totals.weighted / totals.credits) * 100).round() / 100.0;
  }

  /// Derives admission year from a numeric-prefixed CUIMS UID (e.g., `25BCS12345` -> `2025`).
  static int? extractAdmissionYear(String uid) {
    final trimmed = uid.trim();
    final match = RegExp(r'^(\d{2})[A-Za-z]').firstMatch(trimmed);
    if (match == null) return null;
    final twoDigit = int.tryParse(match.group(1)!);
    if (twoDigit == null) return null;
    return 2000 + twoDigit;
  }

  /// Extracts a 4-digit calendar year from a CUIMS session label (e.g., `Dec-2026` -> `2026`).
  static int? extractSessionYear(String label) {
    final match = RegExp(r'\b(20\d{2})\b').firstMatch(label);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static const Map<String, int> _monthOrder = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'sept': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  /// Sort key ordering CUIMS sessions chronologically (`YYYYMM`, plus base bonus so
  /// regular session precedes suffix variants only after date order).
  static int sessionSortKey(String label) {
    final year = extractSessionYear(label) ?? 0;
    final monthMatch = RegExp(r'([A-Za-z]{3,9})').firstMatch(label);
    final monthKey = monthMatch?.group(1)?.toLowerCase() ?? '';
    final month = _monthOrder[monthKey] ??
        (monthKey.length >= 3 ? (_monthOrder[monthKey.substring(0, 3)] ?? 0) : 0);
    return year * 100 + month;
  }

  /// Filters CUIMS `<select>` session options to those relevant to [uid]'s
  /// admission year, sorted newest-first. Falls back to the latest [fallbackLatest]
  /// sessions if admission year cannot be derived or yields no matches.
  static List<MapEntry<String, String>> filterRelevantSessionEntries(
    Map<String, String> rawOptions, {
    required String uid,
    int fallbackLatest = 4,
  }) {
    final valid = rawOptions.entries.where((e) {
      final v = e.key.trim().toLowerCase();
      final t = e.value.trim().toLowerCase();
      if (v.isEmpty || t.isEmpty) return false;
      if (v == '0' || v == '-1' || v.contains('select') || t.contains('select')) {
        return false;
      }
      return true;
    }).toList();

    if (valid.isEmpty) return const [];

    valid.sort((a, b) {
      final ka = sessionSortKey(a.value);
      final kb = sessionSortKey(b.value);
      if (ka != kb) return kb.compareTo(ka);
      // Prefer plain session label before suffix variants like `(I)` / `(YB)`.
      final aHasParen = a.value.contains('(');
      final bHasParen = b.value.contains('(');
      if (aHasParen != bHasParen) return aHasParen ? 1 : -1;
      return a.value.compareTo(b.value);
    });

    final admYear = extractAdmissionYear(uid);
    if (admYear != null) {
      final filtered = valid.where((e) {
        final yr = extractSessionYear(e.value);
        return yr == null || yr >= admYear;
      }).toList();
      if (filtered.isNotEmpty) return filtered;
    }

    return valid.take(fallbackLatest).toList();
  }

  /// Selects target sessions for `incremental` (latest [latestCount] relevant
  /// sessions plus any uncached relevant session) or `fullScan` (all relevant).
  static List<MapEntry<String, String>> selectTargetSessions(
    Map<String, String> rawOptions, {
    required String uid,
    required bool fullScan,
    Set<String> cachedSessionLabels = const {},
    int latestCount = 2,
    int fallbackLatest = 4,
  }) {
    final relevant = filterRelevantSessionEntries(
      rawOptions,
      uid: uid,
      fallbackLatest: fallbackLatest,
    );
    if (fullScan || relevant.isEmpty) return relevant;

    final cachedNorm = cachedSessionLabels
        .map((s) => s.trim().toLowerCase())
        .where((s) => s.isNotEmpty)
        .toSet();
    final selected = <MapEntry<String, String>>[];
    for (var i = 0; i < relevant.length; i++) {
      final entry = relevant[i];
      final normLabel = entry.value.trim().toLowerCase();
      if (i < latestCount || !cachedNorm.contains(normLabel)) {
        selected.add(entry);
      }
    }
    return selected;
  }
}
