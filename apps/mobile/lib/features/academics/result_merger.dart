import 'package:portal_engine/portal_engine.dart';

/// Unified semester view blending authoritative `Final` results with cached
/// `Session` (`Regular`) marks/grades.
class MergedSemesterView {
  const MergedSemesterView({
    required this.semester,
    this.semesterNumber,
    required this.source,
    this.session = '',
    this.category = 'Regular',
    this.officialSgpa,
    this.estimatedSgpa,
    this.cgpa,
    required this.subjects,
  });

  final String semester;
  final int? semesterNumber;
  final String source; // 'final' | 'session'
  final String session;
  final String category;
  final double? officialSgpa;
  final double? estimatedSgpa;
  final double? cgpa;
  final List<SubjectGrade> subjects;

  bool get isUnmergedSession => source == 'session';
  bool get isEstimatedSgpa => officialSgpa == null && estimatedSgpa != null;
  double get displaySgpa => officialSgpa ?? estimatedSgpa ?? 0.0;
  double get totalCredits => subjects.fold(0.0, (s, e) => s + e.credits);

  String get sessionTag {
    final s = session.trim();
    if (s.isEmpty) return '';
    return isUnmergedSession ? 'Session · $s' : s;
  }

  SemesterResult toSemesterResult({double fallbackCgpa = 0.0}) =>
      SemesterResult(
        semester: semester,
        session: session,
        sgpa: displaySgpa,
        cgpa: cgpa ?? fallbackCgpa,
        resultType: category,
        subjects: subjects,
      );
}

class MergedResultsSummary {
  const MergedResultsSummary({
    required this.overviewSemesters,
    required this.finalSemestersChronological,
    required this.allSessions,
    required this.reappearSessions,
    required this.officialCgpa,
    this.estimatedCgpa,
    this.newestUnmergedSemesterLabel,
    required this.totalCredits,
  });

  /// All semesters sorted descending (newest first), blending unmerged
  /// `Session` (`Regular`) semesters above `Final` semesters.
  final List<MergedSemesterView> overviewSemesters;

  /// Only `Final` semesters sorted ascending for the dual-line trajectory chart.
  final List<MergedSemesterView> finalSemestersChronological;

  /// All cached session entries sorted newest session first.
  final List<SessionResultEntry> allSessions;

  /// Subset of session entries representing Reappear / Improvement / Special.
  final List<SessionResultEntry> reappearSessions;

  final double officialCgpa;
  final double? estimatedCgpa;
  final String? newestUnmergedSemesterLabel;
  final double totalCredits;

  bool get hasUnmergedSemester =>
      newestUnmergedSemesterLabel != null &&
      overviewSemesters.any((s) => s.isUnmergedSession);

  bool get hasReappear => reappearSessions.isNotEmpty;
}

/// Pure-Dart deterministic merger uniting `Final` consolidated results and
/// cached `Session` (`Regular` / `Reappear` / `Improvement`) results.
class ResultMerger {
  const ResultMerger._();

  static int? parseSemesterNumber(String raw) {
    final m = RegExp(r'\d+').firstMatch(raw);
    return m != null ? int.tryParse(m.group(0)!) : null;
  }

  static String normalizeSemKey(String raw) {
    final numVal = parseSemesterNumber(raw);
    if (numVal != null) return '$numVal';
    return raw.trim().toLowerCase();
  }

  static String _normalizeTitleKey(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');

  /// Deduplicates session entries that share an identical [SessionResultEntry.contentFingerprint]
  /// (e.g., stale ASP.NET WebForms echoes under `ReappearGoldenChance`, `Summer`,
  /// or `RegularBacklog`). Keeps exactly one authoritative entry per fingerprint:
  /// preferring `isRegular == true`, then the most recent session, then plain
  /// session labels (without parenthetical suffixes), then latest `fetchedAt`.
  static List<SessionResultEntry> deduplicateEntries(
    List<SessionResultEntry> entries,
  ) {
    if (entries.length <= 1) return entries;
    final bestByFingerprint = <String, SessionResultEntry>{};

    bool isBetter(SessionResultEntry candidate, SessionResultEntry current) {
      if (candidate.isRegular != current.isRegular) {
        return candidate.isRegular;
      }
      final kc = ResultGradeCalculator.sessionSortKey(candidate.session);
      final kcur = ResultGradeCalculator.sessionSortKey(current.session);
      if (kc != kcur) return kc > kcur;
      final candParen = candidate.session.contains('(');
      final curParen = current.session.contains('(');
      if (candParen != curParen) return !candParen;
      return candidate.fetchedAt.isAfter(current.fetchedAt);
    }

    for (final entry in entries) {
      final fp = entry.contentFingerprint;
      final prev = bestByFingerprint[fp];
      if (prev == null || isBetter(entry, prev)) {
        bestByFingerprint[fp] = entry;
      }
    }

    final out = bestByFingerprint.values.toList()
      ..sort((a, b) {
        final ka = ResultGradeCalculator.sessionSortKey(a.session);
        final kb = ResultGradeCalculator.sessionSortKey(b.session);
        if (ka != kb) return kb.compareTo(ka);
        if (a.isRegular != b.isRegular) return a.isRegular ? -1 : 1;
        final na = parseSemesterNumber(a.semester) ?? 0;
        final nb = parseSemesterNumber(b.semester) ?? 0;
        return nb.compareTo(na);
      });
    return out;
  }

  static MergedResultsSummary merge({
    required List<SemesterResult> finalResults,
    required List<SessionResultEntry> sessionResults,
  }) {
    final dedupedSessions = deduplicateEntries(sessionResults);

    // 1. Index Regular session entries by normalized semester key (newest wins).
    final regularBySem = <String, SessionResultEntry>{};
    for (final entry in dedupedSessions) {
      if (!entry.isRegular) continue;
      final semKey = normalizeSemKey(entry.semester);
      if (semKey.isEmpty) continue;
      final prev = regularBySem[semKey];
      if (prev == null) {
        regularBySem[semKey] = entry;
      } else {
        final kNew = ResultGradeCalculator.sessionSortKey(entry.session);
        final kPrev = ResultGradeCalculator.sessionSortKey(prev.session);
        if (kNew > kPrev ||
            (kNew == kPrev && entry.fetchedAt.isAfter(prev.fetchedAt))) {
          regularBySem[semKey] = entry;
        }
      }
    }

    // 2. Build authoritative Final semesters enriched with Int/Ext marks from Session.
    final finalViewsChrono = <MergedSemesterView>[];
    final finalSemKeys = <String>{};
    final sortedFinal = [...finalResults]..sort((a, b) {
        final na = parseSemesterNumber(a.semester) ?? 0;
        final nb = parseSemesterNumber(b.semester) ?? 0;
        return na.compareTo(nb);
      });

    for (final fSem in sortedFinal) {
      final semKey = normalizeSemKey(fSem.semester);
      if (semKey.isNotEmpty) finalSemKeys.add(semKey);
      final matchSess = regularBySem[semKey];
      final enrichedSubjects = matchSess == null
          ? fSem.subjects
          : _enrichSubjectsWithSessionMarks(fSem.subjects, matchSess.subjects);

      finalViewsChrono.add(MergedSemesterView(
        semester: fSem.semester,
        semesterNumber: parseSemesterNumber(fSem.semester),
        source: 'final',
        session: fSem.session.trim().isNotEmpty
            ? fSem.session.trim()
            : (matchSess?.session ?? ''),
        category: fSem.resultType.trim().isEmpty ? 'Regular' : fSem.resultType,
        officialSgpa: fSem.sgpa > 0 ? fSem.sgpa : null,
        cgpa: fSem.cgpa > 0 ? fSem.cgpa : null,
        subjects: enrichedSubjects,
      ));
    }

    // 3. Collect unmerged Regular session semesters (not yet inside Final).
    final unmergedViews = <MergedSemesterView>[];
    for (final entry in regularBySem.entries) {
      if (finalSemKeys.contains(entry.key)) continue;
      final sess = entry.value;
      final validSgpa = (sess.sgpa != null && sess.sgpa! > 0) ? sess.sgpa : null;
      final estSgpa = validSgpa == null
          ? (sess.estimatedSgpa ??
              ResultGradeCalculator.estimateSgpa(sess.subjects))
          : null;
      unmergedViews.add(MergedSemesterView(
        semester: sess.semester,
        semesterNumber: parseSemesterNumber(sess.semester),
        source: 'session',
        session: sess.session,
        category: sess.category.trim().isEmpty ? 'Regular' : sess.category,
        officialSgpa: validSgpa,
        estimatedSgpa: estSgpa,
        subjects: sess.subjects,
      ));
    }

    // 4. Overview = unmerged + final sorted descending (newest semester first).
    final overview = <MergedSemesterView>[...unmergedViews, ...finalViewsChrono]
      ..sort((a, b) {
        final na = a.semesterNumber ?? -1;
        final nb = b.semesterNumber ?? -1;
        if (na != nb) return nb.compareTo(na);
        if (a.isUnmergedSession != b.isUnmergedSession) {
          return a.isUnmergedSession ? -1 : 1;
        }
        return ResultGradeCalculator.sessionSortKey(b.session)
            .compareTo(ResultGradeCalculator.sessionSortKey(a.session));
      });

    // 5. Compute official CGPA and optional Est. CGPA across unmerged Regular sems.
    final officialCgpa = sortedFinal.isEmpty ? 0.0 : sortedFinal.last.cgpa;
    double? estimatedCgpa;
    String? newestUnmergedLabel;
    if (unmergedViews.isNotEmpty) {
      unmergedViews.sort((a, b) {
        final na = a.semesterNumber ?? -1;
        final nb = b.semesterNumber ?? -1;
        return nb.compareTo(na);
      });
      newestUnmergedLabel = unmergedViews.first.semester;

      var weightedSum = 0.0;
      var creditSum = 0.0;
      for (final fSem in sortedFinal) {
        final gpaTotals = ResultGradeCalculator.weightedTotals(fSem.subjects);
        final semCr = gpaTotals.credits > 0 ? gpaTotals.credits : fSem.totalCredits;
        if (semCr > 0 && fSem.sgpa > 0) {
          weightedSum += fSem.sgpa * semCr;
          creditSum += semCr;
        }
      }
      var unmergedContributed = false;
      for (final uSem in unmergedViews) {
        if (uSem.officialSgpa != null && uSem.officialSgpa! > 0) {
          final gpaTotals = ResultGradeCalculator.weightedTotals(uSem.subjects);
          final semCr =
              gpaTotals.credits > 0 ? gpaTotals.credits : uSem.totalCredits;
          if (semCr > 0) {
            weightedSum += uSem.officialSgpa! * semCr;
            creditSum += semCr;
            unmergedContributed = true;
          }
        } else {
          final gpaTotals = ResultGradeCalculator.weightedTotals(uSem.subjects);
          if (gpaTotals.credits > 0) {
            weightedSum += gpaTotals.weighted;
            creditSum += gpaTotals.credits;
            unmergedContributed = true;
          }
        }
      }
      if (unmergedContributed && creditSum > 0) {
        estimatedCgpa = ((weightedSum / creditSum) * 100).round() / 100.0;
      }
    }

    // 6. Sort all sessions & filter Reappear / Improvement distinctly.
    final allSessions = [...dedupedSessions]..sort((a, b) {
        final ka = ResultGradeCalculator.sessionSortKey(a.session);
        final kb = ResultGradeCalculator.sessionSortKey(b.session);
        if (ka != kb) return kb.compareTo(ka);
        if (a.isRegular != b.isRegular) return a.isRegular ? -1 : 1;
        final na = parseSemesterNumber(a.semester) ?? 0;
        final nb = parseSemesterNumber(b.semester) ?? 0;
        return nb.compareTo(na);
      });
    final reappear = allSessions
        .where((e) => e.isReappearOrImprovement)
        .toList();

    final totalCredits =
        overview.fold(0.0, (sum, sem) => sum + sem.totalCredits);

    return MergedResultsSummary(
      overviewSemesters: overview,
      finalSemestersChronological: finalViewsChrono,
      allSessions: allSessions,
      reappearSessions: reappear,
      officialCgpa: officialCgpa,
      estimatedCgpa: estimatedCgpa,
      newestUnmergedSemesterLabel: newestUnmergedLabel,
      totalCredits: totalCredits,
    );
  }

  static List<SubjectGrade> _enrichSubjectsWithSessionMarks(
    List<SubjectGrade> finalSubjects,
    List<SubjectGrade> sessionSubjects,
  ) {
    final byCode = <String, SubjectGrade>{};
    final byTitle = <String, SubjectGrade>{};
    for (final s in sessionSubjects) {
      final codeKey = normalizeCourseCode(s.subjectCode);
      if (codeKey.isNotEmpty) byCode[codeKey] = s;
      final titleKey = _normalizeTitleKey(s.subjectName);
      if (titleKey.isNotEmpty) byTitle[titleKey] = s;
    }

    return finalSubjects.map((fs) {
      if (fs.internalMarks != null && fs.externalMarks != null) return fs;
      final codeKey = normalizeCourseCode(fs.subjectCode);
      final titleKey = _normalizeTitleKey(fs.subjectName);
      final match = byCode[codeKey] ?? byTitle[titleKey];
      if (match == null) return fs;
      return fs.copyWith(
        internalMarks: fs.internalMarks ?? match.internalMarks,
        externalMarks: fs.externalMarks ?? match.externalMarks,
      );
    }).toList();
  }
}
