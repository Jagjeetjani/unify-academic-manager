import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../timetable/timetable_helpers.dart';

/// Normalized uppercase key for per-subject attendance goal overrides.
String normalizeSubjectGoalKey(String subjectCode) =>
    subjectCode.trim().toUpperCase();

/// Returns `true` when [subjectCode] has a custom per-subject goal override.
bool hasCustomGoal(AppPreferences prefs, String subjectCode) =>
    prefs.subjectGoals.containsKey(normalizeSubjectGoalKey(subjectCode));

/// Effective attendance goal (60–95%) for [subjectCode], falling back to global target.
int effectiveGoalForSubject(AppPreferences prefs, String subjectCode) {
  final override = prefs.subjectGoals[normalizeSubjectGoalKey(subjectCode)];
  if (override != null) return override.clamp(60, 95);
  return prefs.targetAttendance.round().clamp(60, 95);
}

double effectiveGoalPercentForSubject(
  AppPreferences prefs,
  String subjectCode,
) =>
    effectiveGoalForSubject(prefs, subjectCode).toDouble();

enum AttendanceBand { short, atGoal, safe, notStarted }

/// Classifies [subject] against [goal] (integer percentage 60–95).
AttendanceBand classifyAttendanceBand(SubjectAttendance subject, int goal) {
  if (subject.delivered <= 0) return AttendanceBand.notStarted;
  final g = goal.toDouble();
  if (subject.percentage < g) return AttendanceBand.short;
  final safeSkip = AttendancePredictor.safeToSkip(
    effectiveAttended: subject.effectiveAttended,
    delivered: subject.delivered,
    targetPercent: g,
  );
  return safeSkip >= 1 ? AttendanceBand.safe : AttendanceBand.atGoal;
}

enum UpcomingLectureStatus { present, absent, leave }

class UpcomingLecture {
  const UpcomingLecture({
    required this.id,
    required this.date,
    required this.dayOfWeek,
    required this.slot,
    this.status = UpcomingLectureStatus.present,
  });

  final String id;
  final DateTime date;
  final String dayOfWeek;
  final MergedTimetableSlot slot;
  final UpcomingLectureStatus status;

  int get slotCount => slot.slotCount;
}

const _weekdayShorts = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _isoKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Generates chronological upcoming occurrences for [subject] across [horizonDays]
/// starting the day after [startDate], merging consecutive identical labs via
/// [mergeConsecutiveSlots] so a 2-slot lab yields one card with `slotCount = 2`.
List<UpcomingLecture> generateUpcomingLectures({
  required SubjectAttendance subject,
  required List<TimetableSlot> timetable,
  required DateTime startDate,
  required int horizonDays,
  Set<String> holidayDates = const {},
}) {
  if (timetable.isEmpty || horizonDays <= 0) return const [];
  final subjCode = subject.subjectCode.trim().toLowerCase();
  final subjName = subject.subjectName.trim().toLowerCase();
  final subjType = normalizeSessionType(subject.type);

  // Pre-merge slots per weekday so merged labs stay intact across the horizon.
  final mergedByDay = <String, List<MergedTimetableSlot>>{};
  for (final day in _weekdayShorts) {
    final daySlots = timetable.where((s) => s.dayOfWeek == day).toList();
    if (daySlots.isEmpty) continue;
    final matched = daySlots.where((slot) {
      final sCode = slot.subjectCode.trim().toLowerCase();
      if (subjCode.isNotEmpty && sCode.isNotEmpty) {
        if (sCode != subjCode) return false;
        // Prefer matching session type when code matches.
        return normalizeSessionType(slot.sessionType) == subjType ||
            !daySlots.any(
              (other) =>
                  other.subjectCode.trim().toLowerCase() == subjCode &&
                  normalizeSessionType(other.sessionType) == subjType,
            );
      }
      return subjName.isNotEmpty &&
          slot.subjectName.trim().toLowerCase() == subjName;
    }).toList();
    if (matched.isNotEmpty) {
      mergedByDay[day] = mergeConsecutiveSlots(matched);
    }
  }

  if (mergedByDay.isEmpty) return const [];

  final base = DateTime(startDate.year, startDate.month, startDate.day);
  final out = <UpcomingLecture>[];
  for (var offset = 1; offset <= horizonDays; offset++) {
    final dt = base.add(Duration(days: offset));
    final iso = _isoKey(dt);
    if (holidayDates.contains(iso)) continue;
    final dayName = _weekdayShorts[dt.weekday - 1];
    final slots = mergedByDay[dayName];
    if (slots == null) continue;
    for (final slot in slots) {
      out.add(UpcomingLecture(
        id: '$iso|${slot.startTime}|${slot.subjectCode}|${slot.normalizedType}',
        date: dt,
        dayOfWeek: dayName,
        slot: slot,
      ));
    }
  }
  return out;
}

class PredictorProjection {
  const PredictorProjection({
    required this.presentCount,
    required this.absentCount,
    required this.leaveCount,
    required this.projectedAttended,
    required this.projectedDelivered,
    required this.projectedPercentage,
    required this.safeToSkipAfter,
    required this.mustAttendAfter,
  });

  final int presentCount;
  final int absentCount;
  final int leaveCount;
  final int projectedAttended;
  final int projectedDelivered;
  final double projectedPercentage;
  final int safeToSkipAfter;
  final int mustAttendAfter;
}

/// Computes projected attendance across toggled [lectures].
/// Follows CUIMS & `SubjectAttendance.effectiveAttended` DL/ML convention:
/// both `present` and `leave` count as attended AND delivered (`+slotCount`).
PredictorProjection computePredictorProjection({
  required SubjectAttendance subject,
  required List<UpcomingLecture> lectures,
  required Map<String, UpcomingLectureStatus> overrides,
  required int goalPercent,
}) {
  var present = 0;
  var absent = 0;
  var leave = 0;

  for (final lec in lectures) {
    final status = overrides[lec.id] ?? lec.status;
    switch (status) {
      case UpcomingLectureStatus.present:
        present += lec.slotCount;
      case UpcomingLectureStatus.absent:
        absent += lec.slotCount;
      case UpcomingLectureStatus.leave:
        leave += lec.slotCount;
    }
  }

  final totalEff = subject.effectiveAttended + present + leave;
  final totalDel = subject.delivered + present + absent + leave;
  final pct = totalDel <= 0 ? 0.0 : (totalEff / totalDel) * 100.0;
  final g = goalPercent.toDouble();

  return PredictorProjection(
    presentCount: present,
    absentCount: absent,
    leaveCount: leave,
    projectedAttended: totalEff,
    projectedDelivered: totalDel,
    projectedPercentage: pct,
    safeToSkipAfter: AttendancePredictor.safeToSkip(
      effectiveAttended: totalEff,
      delivered: totalDel,
      targetPercent: g,
    ),
    mustAttendAfter: AttendancePredictor.mustAttend(
      effectiveAttended: totalEff,
      delivered: totalDel,
      targetPercent: g,
    ),
  );
}

class TrajectoryPoint {
  const TrajectoryPoint({
    required this.occurrence,
    required this.status,
    required this.runningPercent,
    required this.runningAttended,
    required this.runningDelivered,
  });

  final UpcomingLecture occurrence;
  final UpcomingLectureStatus status;
  final double runningPercent;
  final int runningAttended;
  final int runningDelivered;
}

class TrajectorySeries {
  const TrajectorySeries({
    required this.startPercent,
    required this.endPercent,
    required this.deltaPercent,
    required this.points,
    required this.presentSlots,
    required this.absentSlots,
    required this.leaveSlots,
    required this.firstHitGoalPoint,
    required this.firstDropBelowGoalPoint,
    required this.projectedNeedToRecover,
    required this.projectedSafeSkip,
    required this.finalAttended,
    required this.finalDelivered,
  });

  final double startPercent;
  final double endPercent;
  final double deltaPercent;
  final List<TrajectoryPoint> points;
  final int presentSlots;
  final int absentSlots;
  final int leaveSlots;
  final TrajectoryPoint? firstHitGoalPoint;
  final TrajectoryPoint? firstDropBelowGoalPoint;
  final int projectedNeedToRecover;
  final int projectedSafeSkip;
  final int finalAttended;
  final int finalDelivered;
}

/// Computes the chronological running attendance trajectory across [occurrences],
/// weighting each step by `occurrence.slotCount` and using CUIMS's DL/ML rule
/// (`present` and `leave` add `+slotCount` to both attended & delivered;
/// `absent` adds `+slotCount` to delivered only).
TrajectorySeries computeTrajectorySeries({
  required SubjectAttendance subject,
  required List<UpcomingLecture> occurrences,
  required Map<String, UpcomingLectureStatus> states,
  required int goalPercent,
}) {
  final startEff = subject.effectiveAttended;
  final startDel = subject.delivered;
  final startPct = startDel <= 0 ? 0.0 : (startEff / startDel) * 100.0;
  final goal = goalPercent.toDouble();

  var curEff = startEff;
  var curDel = startDel;
  var presentSlots = 0;
  var absentSlots = 0;
  var leaveSlots = 0;

  final points = <TrajectoryPoint>[];
  TrajectoryPoint? firstHit;
  TrajectoryPoint? firstDrop;

  for (final occ in occurrences) {
    final st = states[occ.id] ?? occ.status;
    switch (st) {
      case UpcomingLectureStatus.present:
        curEff += occ.slotCount;
        curDel += occ.slotCount;
        presentSlots += occ.slotCount;
      case UpcomingLectureStatus.leave:
        curEff += occ.slotCount;
        curDel += occ.slotCount;
        leaveSlots += occ.slotCount;
      case UpcomingLectureStatus.absent:
        curDel += occ.slotCount;
        absentSlots += occ.slotCount;
    }
    final pct = curDel <= 0 ? 0.0 : (curEff / curDel) * 100.0;
    final pt = TrajectoryPoint(
      occurrence: occ,
      status: st,
      runningPercent: pct,
      runningAttended: curEff,
      runningDelivered: curDel,
    );
    points.add(pt);
    if (firstHit == null && startDel > 0 && startPct < goal && pct >= goal) {
      firstHit = pt;
    }
    if (firstDrop == null && startDel > 0 && startPct >= goal && pct < goal) {
      firstDrop = pt;
    }
  }

  final endPct = points.isEmpty ? startPct : points.last.runningPercent;
  final deltaPct = (startDel <= 0 && points.isNotEmpty)
      ? 0.0
      : (endPct - startPct);

  return TrajectorySeries(
    startPercent: startPct,
    endPercent: endPct,
    deltaPercent: deltaPct,
    points: points,
    presentSlots: presentSlots,
    absentSlots: absentSlots,
    leaveSlots: leaveSlots,
    firstHitGoalPoint: firstHit,
    firstDropBelowGoalPoint: firstDrop,
    projectedNeedToRecover: AttendancePredictor.mustAttend(
      effectiveAttended: curEff,
      delivered: curDel,
      targetPercent: goal,
    ),
    projectedSafeSkip: AttendancePredictor.safeToSkip(
      effectiveAttended: curEff,
      delivered: curDel,
      targetPercent: goal,
    ),
    finalAttended: curEff,
    finalDelivered: curDel,
  );
}
