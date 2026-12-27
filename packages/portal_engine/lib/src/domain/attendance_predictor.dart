import 'dart:math';
import '../models/academic_models.dart';

class SubjectPredictionSummary {
  const SubjectPredictionSummary({
    required this.subjectCode,
    required this.subjectName,
    required this.currentPercentage,
    required this.targetPercentage,
    required this.safeToSkipCount,
    required this.mustAttendCount,
    required this.projectedPercentage,
    required this.plannedClassesInWindow,
    required this.estimatedTargetDate,
  });

  final String subjectCode;
  final String subjectName;
  final double currentPercentage;
  final double targetPercentage;
  final int safeToSkipCount;
  final int mustAttendCount;
  final double projectedPercentage;
  final int plannedClassesInWindow;
  final DateTime? estimatedTargetDate;

  bool get isSafe => currentPercentage >= targetPercentage;
}

class TomorrowSkipAdvice {
  const TomorrowSkipAdvice({
    required this.date,
    required this.safeToSkipAll,
    required this.perSubject,
  });

  final DateTime date;
  final bool safeToSkipAll;
  final List<TomorrowSubjectImpact> perSubject;
}

class TomorrowSubjectImpact {
  const TomorrowSubjectImpact({
    required this.subjectCode,
    required this.subjectName,
    required this.classesTomorrow,
    required this.currentPct,
    required this.afterSkipPct,
    required this.afterAttendPct,
    required this.safeToSkip,
  });

  final String subjectCode;
  final String subjectName;
  final int classesTomorrow;
  final double currentPct;
  final double afterSkipPct;
  final double afterAttendPct;
  final bool safeToSkip;
}

/// Timetable- and holiday-aware attendance bunk & recovery predictor.
class AttendancePredictor {
  const AttendancePredictor._();

  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  /// Number of consecutive classes you can safely skip while staying >= target%.
  static int safeToSkip({
    required int effectiveAttended,
    required int delivered,
    required double targetPercent,
  }) {
    if (delivered <= 0 || targetPercent <= 0) return 0;
    final t = targetPercent / 100.0;
    if ((effectiveAttended / delivered) < t) return 0;
    final raw = (effectiveAttended / t) - delivered;
    return max(0, raw.floor());
  }

  /// Number of consecutive classes you must attend to reach >= target%.
  static int mustAttend({
    required int effectiveAttended,
    required int delivered,
    required double targetPercent,
  }) {
    if (delivered <= 0 || targetPercent >= 100.0) return 0;
    final t = targetPercent / 100.0;
    if ((effectiveAttended / delivered) >= t) return 0;
    final raw = ((t * delivered) - effectiveAttended) / (1.0 - t);
    return max(0, raw.ceil());
  }

  /// Counts how many classes of [subjectCode] occur in [days] starting from [fromDate],
  /// skipping any ISO date present in [holidayDates].
  static int countScheduledClasses({
    required String subjectCode,
    required List<TimetableSlot> timetable,
    required DateTime fromDate,
    required int days,
    Set<String> holidayDates = const {},
  }) {
    var count = 0;
    final start = DateTime(fromDate.year, fromDate.month, fromDate.day);
    for (var i = 1; i <= days; i++) {
      final dt = start.add(Duration(days: i));
      final iso = _isoDate(dt);
      if (holidayDates.contains(iso)) continue;
      final dayName = _dayNames[dt.weekday - 1];
      count += timetable
          .where((s) => s.dayOfWeek == dayName && s.subjectCode == subjectCode)
          .length;
    }
    return count;
  }

  /// Estimates the exact calendar date when attending every scheduled class reaches [targetPercent].
  static DateTime? estimateRecoveryDate({
    required SubjectAttendance subject,
    required List<TimetableSlot> timetable,
    required double targetPercent,
    required DateTime fromDate,
    Set<String> holidayDates = const {},
    int maxLookaheadDays = 120,
  }) {
    final needed = mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: targetPercent,
    );
    if (needed == 0) return fromDate;
    final hasSlots = timetable.any((s) => s.subjectCode == subject.subjectCode);
    if (!hasSlots) return null;

    var attendedSoFar = 0;
    final start = DateTime(fromDate.year, fromDate.month, fromDate.day);
    for (var i = 1; i <= maxLookaheadDays; i++) {
      final dt = start.add(Duration(days: i));
      if (holidayDates.contains(_isoDate(dt))) continue;
      final dayName = _dayNames[dt.weekday - 1];
      final todayCount = timetable
          .where(
            (s) => s.dayOfWeek == dayName && s.subjectCode == subject.subjectCode,
          )
          .length;
      if (todayCount > 0) {
        attendedSoFar += todayCount;
        if (attendedSoFar >= needed) return dt;
      }
    }
    return null;
  }

  /// Simulates attending [extraAttend] and skipping [extraSkip] classes.
  static SubjectPredictionSummary simulate({
    required SubjectAttendance subject,
    required List<TimetableSlot> timetable,
    required double targetPercent,
    int extraAttend = 0,
    int extraSkip = 0,
    int horizonDays = 14,
    DateTime? fromDate,
    Set<String> holidayDates = const {},
  }) {
    final base = fromDate ?? DateTime.now();
    final newDel = subject.delivered + extraAttend + extraSkip;
    final newEff = subject.effectiveAttended + extraAttend;
    final projected = newDel <= 0 ? 100.0 : (newEff / newDel) * 100.0;

    return SubjectPredictionSummary(
      subjectCode: subject.subjectCode,
      subjectName: subject.subjectName,
      currentPercentage: subject.percentage,
      targetPercentage: targetPercent,
      safeToSkipCount: safeToSkip(
        effectiveAttended: subject.effectiveAttended,
        delivered: subject.delivered,
        targetPercent: targetPercent,
      ),
      mustAttendCount: mustAttend(
        effectiveAttended: subject.effectiveAttended,
        delivered: subject.delivered,
        targetPercent: targetPercent,
      ),
      projectedPercentage: projected,
      plannedClassesInWindow: countScheduledClasses(
        subjectCode: subject.subjectCode,
        timetable: timetable,
        fromDate: base,
        days: horizonDays,
        holidayDates: holidayDates,
      ),
      estimatedTargetDate: estimateRecoveryDate(
        subject: subject,
        timetable: timetable,
        targetPercent: targetPercent,
        fromDate: base,
        holidayDates: holidayDates,
      ),
    );
  }

  /// One-tap "Can I skip tomorrow safely?" calculator respecting holidays.
  static TomorrowSkipAdvice evaluateDate({
    required DateTime targetDate,
    required List<SubjectAttendance> subjects,
    required List<TimetableSlot> timetable,
    required double targetPercent,
    Set<String> holidayDates = const {},
  }) {
    final iso = _isoDate(targetDate);
    if (holidayDates.contains(iso)) {
      return TomorrowSkipAdvice(
        date: targetDate,
        safeToSkipAll: true,
        perSubject: const [],
      );
    }

    final dayName = _dayNames[targetDate.weekday - 1];
    final byCode = <String, int>{};
    for (final slot in timetable.where((s) => s.dayOfWeek == dayName)) {
      if (slot.subjectCode.isEmpty) continue;
      byCode[slot.subjectCode] = (byCode[slot.subjectCode] ?? 0) + 1;
    }

    final impacts = <TomorrowSubjectImpact>[];
    for (final s in subjects) {
      final count = byCode[s.subjectCode] ?? 0;
      if (count == 0) continue;
      final afterSkip = ((s.effectiveAttended) / (s.delivered + count)) * 100.0;
      final afterAttend =
          ((s.effectiveAttended + count) / (s.delivered + count)) * 100.0;
      impacts.add(TomorrowSubjectImpact(
        subjectCode: s.subjectCode,
        subjectName: s.subjectName,
        classesTomorrow: count,
        currentPct: s.percentage,
        afterSkipPct: afterSkip,
        afterAttendPct: afterAttend,
        safeToSkip: afterSkip >= targetPercent,
      ));
    }

    return TomorrowSkipAdvice(
      date: targetDate,
      safeToSkipAll: impacts.every((i) => i.safeToSkip),
      perSubject: impacts,
    );
  }

  static String _isoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}
