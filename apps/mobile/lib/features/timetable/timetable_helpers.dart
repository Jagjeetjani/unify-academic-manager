import 'package:portal_engine/portal_engine.dart';

/// Pure-Dart Timetable formatting, consecutive lab merging, room/group cleanup,
/// attendance matching, and slot-aware bunk impact helpers.
class MergedTimetableSlot {
  const MergedTimetableSlot({
    required this.entries,
    required this.startMinutes,
    required this.endMinutes,
    required this.startTime,
    required this.endTime,
  });

  final List<TimetableSlot> entries;
  final int startMinutes;
  final int endMinutes;
  final String startTime;
  final String endTime;

  TimetableSlot get primary => entries.first;
  int get slotCount => entries.length;
  bool get isMerged => entries.length > 1;

  String get dayOfWeek => primary.dayOfWeek;
  String get subjectCode => primary.subjectCode;
  String get subjectName => primary.subjectName;
  String get room => primary.room;
  String get teacherName => primary.teacherName;
  String get group => primary.group;
  String get sessionType => primary.sessionType;
  String get normalizedType => normalizeSessionType(primary.sessionType);
  String get noteKey => classNoteKey(primary);
}

class BunkImpactSummary {
  const BunkImpactSummary({
    required this.currentPercentage,
    required this.afterSkipPercentage,
    required this.afterSkipDelta,
    required this.afterAttendPercentage,
    required this.afterAttendDelta,
    required this.isSafeToSkip,
    required this.safeSkipRemainingAfterSkip,
    required this.mustAttendAfterSkip,
  });

  final double currentPercentage;
  final double afterSkipPercentage;
  final double afterSkipDelta;
  final double afterAttendPercentage;
  final double afterAttendDelta;
  final bool isSafeToSkip;
  final int safeSkipRemainingAfterSkip;
  final int mustAttendAfterSkip;
}

/// Parses `"HH:mm"`, `"H:mm"`, or minute-of-day strings (`"820"`) safely.
int parseTimeMinutes(String time24OrMinutes) {
  final raw = time24OrMinutes.trim();
  if (raw.isEmpty) return 0;
  if (raw.contains(':')) {
    final parts = raw.split(':');
    final h = int.tryParse(parts[0].trim()) ?? 0;
    final mPart = parts.length > 1 ? parts[1].replaceAll(RegExp(r'[^0-9]'), '') : '0';
    final m = int.tryParse(mPart) ?? 0;
    final isPm = raw.toUpperCase().contains('PM');
    final isAm = raw.toUpperCase().contains('AM');
    var hour = h;
    if (isPm && hour < 12) hour += 12;
    if (isAm && hour == 12) hour = 0;
    return (hour * 60 + m).clamp(0, 24 * 60 - 1);
  }
  final mins = int.tryParse(raw);
  if (mins != null) return mins.clamp(0, 24 * 60 - 1);
  return 0;
}

/// Returns `"AM"` or `"PM"` for a 24h time string or minute-of-day value.
String formatPeriodToken(String time24OrMinutes) {
  final totalMins = parseTimeMinutes(time24OrMinutes);
  return (totalMins ~/ 60) >= 12 ? 'PM' : 'AM';
}

/// Formats a class time in 12-hour format (default) or 24-hour format.
String formatClassTime(
  String time24OrMinutes, {
  required bool use24Hour,
  bool includePeriod = true,
}) {
  final totalMins = parseTimeMinutes(time24OrMinutes);
  final h24 = totalMins ~/ 60;
  final m = (totalMins % 60).toString().padLeft(2, '0');
  if (use24Hour) {
    return '${h24.toString().padLeft(2, '0')}:$m';
  }
  final period = h24 >= 12 ? 'PM' : 'AM';
  final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
  return includePeriod ? '$h12:$m $period' : '$h12:$m';
}

/// Formats a time range consistently across cards, summaries, sheets, and week view.
String formatTimeRange(
  String start,
  String end, {
  required bool use24Hour,
}) {
  final s = formatClassTime(start, use24Hour: use24Hour);
  final e = formatClassTime(end, use24Hour: use24Hour);
  return '$s – $e';
}

/// Normalizes session type tokens to `'LEC'`, `'LAB'`, or `'TUT'`.
String normalizeSessionType(String raw) => switch (raw.trim().toUpperCase()) {
      'P' || 'LAB' || 'PRACTICAL' => 'LAB',
      'T' || 'TUT' || 'TUTORIAL' => 'TUT',
      _ => 'LEC',
    };

/// Strips redundant leading prefixes like `"Room Block-"` or `"Room "`.
String formatRoomLabel(String raw) {
  var s = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return 'TBA';
  s = s.replaceFirst(
    RegExp(r'^(?:room\s+block[- ]*|block[- ]*|room\s+)', caseSensitive: false),
    '',
  ).trim();
  return s.isEmpty ? 'TBA' : s;
}

/// Extracts building/block code (e.g. `"C1"`, `"B1"`, `"D6"`) for move detection.
String? extractBlockCode(String raw) {
  final cleaned = formatRoomLabel(raw);
  if (cleaned.isEmpty ||
      cleaned.toUpperCase() == 'TBA' ||
      cleaned.toLowerCase() == 'online') {
    return null;
  }
  final match = RegExp(r'^([A-Za-z]{1,2}\d+)\b').firstMatch(cleaned);
  return match?.group(1)?.toUpperCase();
}

/// Formats bare single-token groups (`"B"`, `"G1"`) as `"Grp B"` / `"Grp G1"`.
String formatGroupLabel(String raw) {
  final s = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return '';
  final lower = s.toLowerCase();
  if (lower == 'all' ||
      lower == 'gp-all' ||
      lower == 'all group' ||
      lower == 'all groups') {
    return 'All';
  }
  if (!lower.startsWith('grp ') &&
      !lower.startsWith('group ') &&
      RegExp(r'^[A-Za-z0-9-]+$').hasMatch(s)) {
    return 'Grp $s';
  }
  return s;
}

/// Stable local key for persisted quick class notes.
String classNoteKey(TimetableSlot slot) {
  final id = slot.subjectCode.trim().isNotEmpty
      ? slot.subjectCode.trim().toLowerCase()
      : slot.subjectName.trim().toLowerCase();
  return '${slot.dayOfWeek}|$id|${slot.startTime.trim()}';
}

/// Merges consecutive identical slots on the same day when gap `<= 5` minutes.
List<MergedTimetableSlot> mergeConsecutiveSlots(List<TimetableSlot> daySlots) {
  if (daySlots.isEmpty) return const [];
  final sorted = [...daySlots]
    ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

  String mergeKey(TimetableSlot s) {
    final subj = s.subjectCode.trim().isNotEmpty
        ? s.subjectCode.trim().toLowerCase()
        : s.subjectName.trim().toLowerCase();
    final type = normalizeSessionType(s.sessionType);
    final room = formatRoomLabel(s.room).toLowerCase();
    final teacher = s.teacherName.trim().toLowerCase();
    final group = formatGroupLabel(s.group).toLowerCase();
    return '$subj|$type|$room|$teacher|$group';
  }

  final out = <MergedTimetableSlot>[];
  var current = <TimetableSlot>[sorted.first];
  var currentEnd = sorted.first.endMinutes;
  var currentEndStr = sorted.first.endTime;

  for (var i = 1; i < sorted.length; i++) {
    final next = sorted[i];
    final prev = current.last;
    final gap = next.startMinutes - currentEnd;
    if (mergeKey(next) == mergeKey(prev) && gap >= -5 && gap <= 5) {
      current.add(next);
      if (next.endMinutes >= currentEnd) {
        currentEnd = next.endMinutes;
        currentEndStr = next.endTime;
      }
    } else {
      out.add(MergedTimetableSlot(
        entries: current,
        startMinutes: current.first.startMinutes,
        endMinutes: currentEnd,
        startTime: current.first.startTime,
        endTime: currentEndStr,
      ));
      current = <TimetableSlot>[next];
      currentEnd = next.endMinutes;
      currentEndStr = next.endTime;
    }
  }
  out.add(MergedTimetableSlot(
    entries: current,
    startMinutes: current.first.startMinutes,
    endMinutes: currentEnd,
    startTime: current.first.startTime,
    endTime: currentEndStr,
  ));
  return out;
}

/// Matches a timetable slot to an attendance subject by code (+ type tie-break),
/// falling back to normalized subject name.
SubjectAttendance? matchAttendanceForSlot(
  TimetableSlot slot,
  List<SubjectAttendance> subjects,
) {
  if (subjects.isEmpty) return null;
  final slotCode = slot.subjectCode.trim().toLowerCase();
  final slotType = normalizeSessionType(slot.sessionType);
  if (slotCode.isNotEmpty) {
    final codeMatches = subjects
        .where((a) => a.subjectCode.trim().toLowerCase() == slotCode)
        .toList();
    if (codeMatches.length == 1) return codeMatches.first;
    if (codeMatches.length > 1) {
      final typeMatch = codeMatches
          .where((a) => normalizeSessionType(a.type) == slotType)
          .firstOrNull;
      return typeMatch ?? codeMatches.first;
    }
  }

  final slotName = slot.subjectName.trim().toLowerCase();
  if (slotName.isNotEmpty) {
    final nameMatch = subjects
        .where((a) => a.subjectName.trim().toLowerCase() == slotName)
        .firstOrNull;
    if (nameMatch != null) return nameMatch;
  }
  return null;
}

/// Formats compact duration (`"45m"`, `"1h 15m"`, `"2h"`).
String formatDurationCompact(int minutes) {
  final mins = minutes < 0 ? 0 : minutes;
  if (mins < 60) return '${mins}m';
  final h = mins ~/ 60;
  final m = mins % 60;
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// Simulates skipping or attending [slotCount] lectures against [targetPercent].
BunkImpactSummary computeBunkImpact({
  required SubjectAttendance subject,
  required int slotCount,
  required double targetPercent,
}) {
  final count = slotCount < 1 ? 1 : slotCount;
  final eff = subject.effectiveAttended;
  final del = subject.delivered;
  final curPct = del <= 0 ? 0.0 : (eff / del) * 100.0;

  final skipDel = del + count;
  final skipPct = skipDel <= 0 ? 0.0 : (eff / skipDel) * 100.0;

  final attendDel = del + count;
  final attendEff = eff + count;
  final attendPct = attendDel <= 0 ? 0.0 : (attendEff / attendDel) * 100.0;

  return BunkImpactSummary(
    currentPercentage: curPct,
    afterSkipPercentage: skipPct,
    afterSkipDelta: skipPct - curPct,
    afterAttendPercentage: attendPct,
    afterAttendDelta: attendPct - curPct,
    isSafeToSkip: skipPct >= targetPercent,
    safeSkipRemainingAfterSkip: AttendancePredictor.safeToSkip(
      effectiveAttended: eff,
      delivered: skipDel,
      targetPercent: targetPercent,
    ),
    mustAttendAfterSkip: AttendancePredictor.mustAttend(
      effectiveAttended: eff,
      delivered: skipDel,
      targetPercent: targetPercent,
    ),
  );
}
