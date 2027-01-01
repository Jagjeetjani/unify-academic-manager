import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../features/campus/datesheet_helpers.dart';
import 'academic_calendar_engine.dart';

/// Anonymous, zero-PII one-way SHA-256 user identifier for Duo Mode v1.
/// Never sends or stores raw student UIDs in Firestore or logs.
String computeUserKey(String uid) {
  final normalized = uid.trim().toUpperCase();
  return sha256.convert(utf8.encode('unify_duo_v1:$normalized')).toString();
}

/// Compact timetable slot representation stored inside Duo Firestore documents.
class DuoSlot {
  const DuoSlot({
    required this.weekday,
    required this.startMin,
    required this.endMin,
    required this.label,
    required this.isLab,
    this.room,
  });

  /// `1 = Mon .. 6 = Sat`.
  final int weekday;
  final int startMin;
  final int endMin;
  final String? room;
  final String label;
  final bool isLab;

  DuoSlot stripRoom() => DuoSlot(
        weekday: weekday,
        startMin: startMin,
        endMin: endMin,
        room: null,
        label: label,
        isLab: isLab,
      );

  static int _weekdayFromShort(String raw) => switch (raw.trim().toLowerCase()) {
        'mon' || 'monday' => 1,
        'tue' || 'tues' || 'tuesday' => 2,
        'wed' || 'wednesday' => 3,
        'thu' || 'thur' || 'thurs' || 'thursday' => 4,
        'fri' || 'friday' => 5,
        'sat' || 'saturday' => 6,
        _ => 0,
      };

  static bool _isLabSession(String sessionType) {
    final t = sessionType.trim().toUpperCase();
    return t == 'P' || t == 'LAB' || t == 'PRACTICAL';
  }

  static String cleanLabel(String raw) {
    final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.isEmpty) return 'Class';
    return collapsed.length > 40 ? collapsed.substring(0, 40).trim() : collapsed;
  }

  static String? cleanRoom(String? raw) {
    if (raw == null) return null;
    final cleaned = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceFirst(
          RegExp(r'^(?:room\s+block[- ]*|block[- ]*|room\s+)',
              caseSensitive: false),
          '',
        )
        .trim();
    if (cleaned.isEmpty || cleaned.toUpperCase() == 'TBA') return null;
    return cleaned.length > 24 ? cleaned.substring(0, 24).trim() : cleaned;
  }

  static DuoSlot? fromTimetableSlot(
    TimetableSlot s, {
    required bool shareRooms,
  }) {
    final wd = _weekdayFromShort(s.dayOfWeek);
    if (wd < 1 || wd > 6) return null;
    if (s.endMinutes <= s.startMinutes) return null;
    return DuoSlot(
      weekday: wd,
      startMin: s.startMinutes.clamp(0, 1439),
      endMin: s.endMinutes.clamp(1, 1440),
      room: shareRooms ? cleanRoom(s.room) : null,
      label: cleanLabel(s.subjectName.isNotEmpty ? s.subjectName : s.subjectCode),
      isLab: _isLabSession(s.sessionType),
    );
  }

  Map<String, dynamic> toJson({bool stripRoomValue = false}) => {
        'w': weekday,
        's': startMin,
        'e': endMin,
        'r': stripRoomValue ? null : room,
        'l': label,
        'b': isLab,
      };

  factory DuoSlot.fromJson(Map<String, dynamic> j) {
    final wd = (j['w'] ?? j['weekday'] ?? 0);
    final sm = (j['s'] ?? j['startMin'] ?? 0);
    final em = (j['e'] ?? j['endMin'] ?? 0);
    final rawRoom = (j['r'] ?? j['room'])?.toString();
    final rawLabel = (j['l'] ?? j['label'] ?? 'Class').toString();
    final rawLab = j['b'] ?? j['isLab'] ?? false;
    return DuoSlot(
      weekday: wd is num ? wd.toInt() : (int.tryParse('$wd') ?? 1),
      startMin: sm is num ? sm.toInt() : (int.tryParse('$sm') ?? 0),
      endMin: em is num ? em.toInt() : (int.tryParse('$em') ?? 0),
      room: cleanRoom(rawRoom),
      label: cleanLabel(rawLabel),
      isLab: rawLab == true,
    );
  }
}

/// Opt-in per-member Duo v2 sharing permissions (client-side gated).
class DuoSharingPrefs {
  const DuoSharingPrefs({
    this.schedule = true,
    this.attendance = false,
    this.marks = false,
    this.datesheet = false,
  });

  final bool schedule;
  final bool attendance;
  final bool marks;
  final bool datesheet;

  DuoSharingPrefs copyWith({
    bool? schedule,
    bool? attendance,
    bool? marks,
    bool? datesheet,
  }) =>
      DuoSharingPrefs(
        schedule: schedule ?? this.schedule,
        attendance: attendance ?? this.attendance,
        marks: marks ?? this.marks,
        datesheet: datesheet ?? this.datesheet,
      );

  Map<String, dynamic> toJson() => {
        'schedule': schedule,
        'attendance': attendance,
        'marks': marks,
        'datesheet': datesheet,
      };

  factory DuoSharingPrefs.fromMap(Map<String, dynamic>? m) {
    if (m == null) return const DuoSharingPrefs();
    return DuoSharingPrefs(
      schedule: m['schedule'] is bool ? m['schedule'] as bool : true,
      attendance: m['attendance'] == true,
      marks: m['marks'] == true,
      datesheet: m['datesheet'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DuoSharingPrefs &&
          schedule == other.schedule &&
          attendance == other.attendance &&
          marks == other.marks &&
          datesheet == other.datesheet;

  @override
  int get hashCode => Object.hash(schedule, attendance, marks, datesheet);
}

class DuoSharedSubjectAttendance {
  const DuoSharedSubjectAttendance({
    required this.code,
    required this.name,
    required this.pct,
    required this.attended,
    required this.delivered,
  });

  final String code;
  final String name;
  final double pct;
  final int attended;
  final int delivered;

  bool get isAtRisk => pct < 75.0;

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'pct': double.parse(pct.toStringAsFixed(1)),
        'attended': attended,
        'delivered': delivered,
      };

  factory DuoSharedSubjectAttendance.fromMap(Map<String, dynamic> m) =>
      DuoSharedSubjectAttendance(
        code: (m['code'] ?? '').toString().trim(),
        name: DuoSlot.cleanLabel((m['name'] ?? '').toString()),
        pct: (m['pct'] as num?)?.toDouble() ?? 0.0,
        attended: (m['attended'] as num?)?.toInt() ?? 0,
        delivered: (m['delivered'] as num?)?.toInt() ?? 0,
      );
}

class DuoAttendanceSummary {
  const DuoAttendanceSummary({
    required this.overallPct,
    required this.atRiskCount,
    required this.subjects,
  });

  final double overallPct;
  final int atRiskCount;
  final List<DuoSharedSubjectAttendance> subjects;

  factory DuoAttendanceSummary.fromAttendance(
    List<SubjectAttendance> list, {
    double riskThreshold = 75.0,
  }) {
    var totalAtt = 0;
    var totalDel = 0;
    var risk = 0;
    final shared = <DuoSharedSubjectAttendance>[];
    for (final s in list) {
      if (s.delivered <= 0) continue;
      totalAtt += s.effectiveAttended;
      totalDel += s.delivered;
      if (s.percentage < riskThreshold) risk++;
      shared.add(DuoSharedSubjectAttendance(
        code: s.subjectCode.trim(),
        name: DuoSlot.cleanLabel(s.subjectName.isNotEmpty ? s.subjectName : s.subjectCode),
        pct: double.parse(s.percentage.toStringAsFixed(1)),
        attended: s.effectiveAttended,
        delivered: s.delivered,
      ));
    }
    shared.sort((a, b) => a.pct.compareTo(b.pct));
    final overall = totalDel > 0
        ? double.parse(((totalAtt / totalDel) * 100.0).toStringAsFixed(1))
        : 0.0;
    return DuoAttendanceSummary(
      overallPct: overall,
      atRiskCount: risk,
      subjects: shared.take(20).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'overallPct': double.parse(overallPct.toStringAsFixed(1)),
        'atRiskCount': atRiskCount,
        'subjects': [for (final s in subjects.take(20)) s.toJson()],
      };

  factory DuoAttendanceSummary.fromMap(Map<String, dynamic> m) =>
      DuoAttendanceSummary(
        overallPct: (m['overallPct'] as num?)?.toDouble() ?? 0.0,
        atRiskCount: (m['atRiskCount'] as num?)?.toInt() ?? 0,
        subjects: (m['subjects'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => DuoSharedSubjectAttendance.fromMap(
                  Map<String, dynamic>.from(
                    e.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                ))
            .take(20)
            .toList(),
      );
}

class DuoSharedSubjectMark {
  const DuoSharedSubjectMark({
    required this.code,
    required this.name,
    required this.internal,
    required this.grade,
  });

  final String code;
  final String name;
  final String internal;
  final String grade;

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'internal': internal,
        'grade': grade,
      };

  factory DuoSharedSubjectMark.fromMap(Map<String, dynamic> m) =>
      DuoSharedSubjectMark(
        code: (m['code'] ?? '').toString().trim(),
        name: DuoSlot.cleanLabel((m['name'] ?? '').toString()),
        internal: (m['internal'] ?? '').toString().trim(),
        grade: (m['grade'] ?? '').toString().trim(),
      );
}

class DuoMarksSummary {
  const DuoMarksSummary({
    required this.cgpa,
    required this.latestSgpa,
    required this.latestSem,
    required this.subjects,
  });

  final double cgpa;
  final double latestSgpa;
  final String latestSem;
  final List<DuoSharedSubjectMark> subjects;

  factory DuoMarksSummary.fromAcademicData({
    required List<SemesterResult> results,
    required List<SubjectMarks> marks,
  }) {
    final sorted = [...results]..sort((a, b) {
        final na = int.tryParse(RegExp(r'\d+').firstMatch(a.semester)?.group(0) ?? '') ?? 0;
        final nb = int.tryParse(RegExp(r'\d+').firstMatch(b.semester)?.group(0) ?? '') ?? 0;
        return na.compareTo(nb);
      });
    final latest = sorted.isNotEmpty ? sorted.last : null;
    final cgpa = latest?.cgpa ?? 0.0;
    final latestSgpa = latest?.sgpa ?? 0.0;
    final rawSem = latest?.semester.trim() ?? '';
    final latestSem = rawSem.length > 24 ? rawSem.substring(0, 24) : rawSem;

    String fmtNum(double v) =>
        (v - v.roundToDouble()).abs() < 0.05 ? '${v.round()}' : v.toStringAsFixed(1);

    final internalByCode = <String, String>{};
    for (final m in marks) {
      if (m.totalMax <= 0) continue;
      final key = normalizeCourseCode(m.subjectCode);
      internalByCode[key] = '${fmtNum(m.totalObtained)}/${fmtNum(m.totalMax)}';
    }

    final shared = <DuoSharedSubjectMark>[];
    if (latest != null) {
      for (final sg in latest.subjects.take(20)) {
        final key = normalizeCourseCode(sg.subjectCode);
        final intStr = sg.internalMarks != null
            ? fmtNum(sg.internalMarks!)
            : (internalByCode[key] ?? '');
        shared.add(DuoSharedSubjectMark(
          code: sg.subjectCode.trim(),
          name: DuoSlot.cleanLabel(
            sg.subjectName.isNotEmpty ? sg.subjectName : sg.subjectCode,
          ),
          internal: intStr,
          grade: sg.grade.trim(),
        ));
      }
    } else {
      for (final m in marks.take(20)) {
        shared.add(DuoSharedSubjectMark(
          code: m.subjectCode.trim(),
          name: DuoSlot.cleanLabel(
            m.subjectName.isNotEmpty ? m.subjectName : m.subjectCode,
          ),
          internal: m.totalMax > 0
              ? '${fmtNum(m.totalObtained)}/${fmtNum(m.totalMax)}'
              : '',
          grade: '',
        ));
      }
    }

    return DuoMarksSummary(
      cgpa: double.parse(cgpa.toStringAsFixed(2)),
      latestSgpa: double.parse(latestSgpa.toStringAsFixed(2)),
      latestSem: latestSem,
      subjects: shared.take(20).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'cgpa': double.parse(cgpa.toStringAsFixed(2)),
        'latestSgpa': double.parse(latestSgpa.toStringAsFixed(2)),
        'latestSem': latestSem,
        'subjects': [for (final s in subjects.take(20)) s.toJson()],
      };

  factory DuoMarksSummary.fromMap(Map<String, dynamic> m) => DuoMarksSummary(
        cgpa: (m['cgpa'] as num?)?.toDouble() ?? 0.0,
        latestSgpa: (m['latestSgpa'] as num?)?.toDouble() ?? 0.0,
        latestSem: (m['latestSem'] ?? '').toString().trim(),
        subjects: (m['subjects'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => DuoSharedSubjectMark.fromMap(
                  Map<String, dynamic>.from(
                    e.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                ))
            .take(20)
            .toList(),
      );
}

class DuoSharedExam {
  const DuoSharedExam({
    required this.code,
    required this.name,
    required this.date,
    required this.slot,
  });

  final String code;
  final String name;
  /// ISO date `yyyy-MM-dd` or raw CUIMS label when unparseable.
  final String date;
  final String slot;

  DateTime? get parsedDate => DateTime.tryParse(date);

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'date': date,
        'slot': slot,
      };

  factory DuoSharedExam.fromMap(Map<String, dynamic> m) => DuoSharedExam(
        code: (m['code'] ?? '').toString().trim(),
        name: DuoSlot.cleanLabel((m['name'] ?? '').toString()),
        date: (m['date'] ?? '').toString().trim(),
        slot: (m['slot'] ?? '').toString().trim(),
      );
}

class DuoDatesheetSummary {
  const DuoDatesheetSummary({required this.upcoming});

  final List<DuoSharedExam> upcoming;

  factory DuoDatesheetSummary.fromDateSheet(
    List<ExamScheduleEntry> entries, {
    required DateTime now,
  }) {
    final todayStart = DateTime(now.year, now.month, now.day);
    final parsed = <(DateTime, ExamScheduleEntry)>[];
    for (final e in entries) {
      final dt = parseExamStartDateTime(e);
      if (dt == null) continue;
      if (dt.isBefore(todayStart)) continue;
      parsed.add((dt, e));
    }
    parsed.sort((a, b) => a.$1.compareTo(b.$1));

    final items = <DuoSharedExam>[];
    for (final (dt, e) in parsed.take(8)) {
      final isoDate =
          '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      final slot = dt.hour < 12
          ? 'Morning'
          : (dt.hour < 17 ? 'Afternoon' : 'Evening');
      items.add(DuoSharedExam(
        code: e.subjectCode.trim(),
        name: DuoSlot.cleanLabel(
          e.subjectName.isNotEmpty ? e.subjectName : e.subjectCode,
        ),
        date: isoDate,
        slot: slot,
      ));
    }
    return DuoDatesheetSummary(upcoming: items);
  }

  Map<String, dynamic> toJson() => {
        'upcoming': [for (final u in upcoming.take(8)) u.toJson()],
      };

  factory DuoDatesheetSummary.fromMap(Map<String, dynamic> m) =>
      DuoDatesheetSummary(
        upcoming: (m['upcoming'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => DuoSharedExam.fromMap(
                  Map<String, dynamic>.from(
                    e.map((k, v) => MapEntry(k.toString(), v)),
                  ),
                ))
            .take(8)
            .toList(),
      );
}

/// Zero-typing 1-tap Campus Ping presets stored inside `duos/{duoId}.latestPing`.
enum DuoPingType {
  chai('chai', '☕', 'Chai / Coffee?'),
  bunk('bunk', '🏃', 'Bunking next?'),
  seat('seat', '🪑', 'Save me a seat'),
  library('library', '📚', 'Library?'),
  safe('safe', '✅', 'Reached safe');

  const DuoPingType(this.id, this.emoji, this.label);
  final String id;
  final String emoji;
  final String label;

  static DuoPingType fromId(String? raw) {
    final key = (raw ?? '').trim().toLowerCase();
    return DuoPingType.values.firstWhere(
      (t) => t.id == key,
      orElse: () => DuoPingType.chai,
    );
  }
}

class DuoPing {
  const DuoPing({
    required this.id,
    required this.type,
    required this.fromKey,
    required this.sentAt,
    this.ackBy,
  });

  static const int cooldownSeconds = 30;
  static const Duration freshWindow = Duration(minutes: 15);

  final String id;
  final DuoPingType type;
  final String fromKey;
  final DateTime sentAt;
  final String? ackBy;

  bool isIncomingFor(String myUserKey) => fromKey != myUserKey;

  bool isFreshAt(DateTime now) {
    final age = now.difference(sentAt);
    return age < freshWindow && age.inMinutes >= -2;
  }

  bool isAcknowledgedBy(String myUserKey) => ackBy == myUserKey;

  String get displayText => '${type.emoji} ${type.label}';

  static int remainingCooldownSeconds({
    required DateTime? lastSentAt,
    required DateTime now,
    int cooldownSec = cooldownSeconds,
  }) {
    if (lastSentAt == null) return 0;
    final elapsed = now.difference(lastSentAt).inSeconds;
    if (elapsed < 0) return 0;
    final rem = cooldownSec - elapsed;
    return rem > 0 ? rem : 0;
  }

  DuoPing copyWith({String? ackBy}) => DuoPing(
        id: id,
        type: type,
        fromKey: fromKey,
        sentAt: sentAt,
        ackBy: ackBy ?? this.ackBy,
      );

  Map<String, dynamic> toFirestoreMap() => {
        'id': id,
        'type': type.id,
        'fromKey': fromKey,
        'sentAt': sentAt.toUtc().toIso8601String(),
        'ackBy': ackBy,
      };

  static DuoPing? fromMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    final id = (m['id'] ?? '').toString().trim();
    final fromKey = (m['fromKey'] ?? '').toString().trim();
    final sentAt = DateTime.tryParse((m['sentAt'] ?? '').toString());
    if (id.isEmpty || fromKey.isEmpty || sentAt == null) return null;
    final rawAck = m['ackBy']?.toString().trim();
    return DuoPing(
      id: id,
      type: DuoPingType.fromId(m['type']?.toString()),
      fromKey: fromKey,
      sentAt: sentAt,
      ackBy: (rawAck == null || rawAck.isEmpty) ? null : rawAck,
    );
  }
}

enum DuoFocusState {
  idle('idle'),
  running('running'),
  paused('paused');

  const DuoFocusState(this.id);
  final String id;

  static DuoFocusState fromId(String? raw) => switch ((raw ?? '').trim().toLowerCase()) {
        'running' => DuoFocusState.running,
        'paused' => DuoFocusState.paused,
        _ => DuoFocusState.idle,
      };
}

/// Shared Pomodoro focus timer state stored inside `duos/{duoId}.focusSession`.
/// Writes happen ONLY on Start, Pause, Resume, or End — zero per-second writes.
class DuoFocusSession {
  const DuoFocusSession({
    required this.state,
    required this.durationSec,
    required this.remainingSec,
    this.startedAt,
    required this.updatedBy,
    required this.label,
  });

  final DuoFocusState state;
  final int durationSec;
  final int remainingSec;
  final DateTime? startedAt;
  final String updatedBy;
  final String label;

  static String labelForDuration(int durationSec) =>
      durationSec >= 3000 ? '50m Deep Work' : '25m Focus';

  factory DuoFocusSession.start({
    required int durationSec,
    required String updatedBy,
    required DateTime now,
  }) {
    final safeDur = durationSec.clamp(60, 7200);
    return DuoFocusSession(
      state: DuoFocusState.running,
      durationSec: safeDur,
      remainingSec: safeDur,
      startedAt: now.toUtc(),
      updatedBy: updatedBy,
      label: labelForDuration(safeDur),
    );
  }

  factory DuoFocusSession.idle({
    required String updatedBy,
    int durationSec = 1500,
  }) =>
      DuoFocusSession(
        state: DuoFocusState.idle,
        durationSec: durationSec.clamp(60, 7200),
        remainingSec: durationSec.clamp(60, 7200),
        startedAt: null,
        updatedBy: updatedBy,
        label: labelForDuration(durationSec),
      );

  /// Computes live remaining seconds locally with zero network calls.
  int liveRemainingSec(DateTime now) {
    if (state == DuoFocusState.running && startedAt != null) {
      final elapsed = math.max(0, now.toUtc().difference(startedAt!.toUtc()).inSeconds);
      return math.max(0, remainingSec - elapsed);
    }
    return remainingSec.clamp(0, durationSec);
  }

  double progressAt(DateTime now) {
    if (durationSec <= 0) return 0.0;
    return (1.0 - (liveRemainingSec(now) / durationSec)).clamp(0.0, 1.0);
  }

  DateTime? focusEndAt(DateTime now) {
    if (state != DuoFocusState.running) return null;
    final rem = liveRemainingSec(now);
    if (rem <= 0) return null;
    return now.toUtc().add(Duration(seconds: rem));
  }

  bool isActiveAt(DateTime now) {
    if (state == DuoFocusState.paused) return remainingSec > 0;
    if (state == DuoFocusState.running) return liveRemainingSec(now) > 0;
    return false;
  }

  DuoFocusSession pause(DateTime now, String byKey) => DuoFocusSession(
        state: DuoFocusState.paused,
        durationSec: durationSec,
        remainingSec: liveRemainingSec(now),
        startedAt: null,
        updatedBy: byKey,
        label: label,
      );

  DuoFocusSession resume(DateTime now, String byKey) => DuoFocusSession(
        state: DuoFocusState.running,
        durationSec: durationSec,
        remainingSec: remainingSec.clamp(1, durationSec),
        startedAt: now.toUtc(),
        updatedBy: byKey,
        label: label,
      );

  static String formatCountdown(int totalSeconds) {
    final safe = math.max(0, totalSeconds);
    final mins = safe ~/ 60;
    final secs = safe % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toFirestoreMap() => {
        'state': state.id,
        'durationSec': durationSec,
        'remainingSec': remainingSec,
        'startedAt': startedAt?.toUtc().toIso8601String(),
        'updatedBy': updatedBy,
        'label': label,
      };

  static DuoFocusSession? fromMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    final updatedBy = (m['updatedBy'] ?? '').toString().trim();
    if (updatedBy.isEmpty) return null;
    final dur = ((m['durationSec'] as num?)?.toInt() ?? 1500).clamp(60, 7200);
    final rem = ((m['remainingSec'] as num?)?.toInt() ?? dur).clamp(0, dur);
    final startedAtRaw = m['startedAt']?.toString();
    final label = (m['label'] ?? '').toString().trim();
    return DuoFocusSession(
      state: DuoFocusState.fromId(m['state']?.toString()),
      durationSec: dur,
      remainingSec: rem,
      startedAt: (startedAtRaw == null || startedAtRaw.isEmpty)
          ? null
          : DateTime.tryParse(startedAtRaw),
      updatedBy: updatedBy,
      label: label.isEmpty ? labelForDuration(dur) : label,
    );
  }
}

/// Anonymous member payload stored inside `duos/{duoId}` and `duo_codes/{code}`.
class DuoMemberProfile {
  const DuoMemberProfile({
    required this.userKey,
    required this.nickname,
    required this.stayMode,
    required this.shareRooms,
    required this.slotsHash,
    required this.slots,
    this.cutoffMin,
    this.updatedAt,
    this.sharing = const DuoSharingPrefs(),
    this.attendanceSummary,
    this.marksSummary,
    this.datesheetSummary,
  });

  final String userKey;
  final String nickname;
  /// `'H'` (Hostel) or `'D'` (Day Scholar).
  final String stayMode;
  /// Optional minute-of-day cutoff (`0..1439`), e.g. `20:30` = `1230`.
  final int? cutoffMin;
  final bool shareRooms;
  final String slotsHash;
  final List<DuoSlot> slots;
  final DateTime? updatedAt;
  final DuoSharingPrefs sharing;
  final DuoAttendanceSummary? attendanceSummary;
  final DuoMarksSummary? marksSummary;
  final DuoDatesheetSummary? datesheetSummary;

  /// Canonical room-stripped slot list obeying [shareRooms].
  List<DuoSlot> get sanitizedSlots =>
      shareRooms ? slots : [for (final s in slots) s.stripRoom()];

  static String normalizeNickname(String raw) {
    final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return 'Partner';
    return clean.length > 32 ? clean.substring(0, 32).trim() : clean;
  }

  static String normalizeStayMode(String raw) {
    final upper = raw.trim().toUpperCase();
    return upper == 'D' || upper == 'DAYSCHOLAR' || upper == 'DAY_SCHOLAR'
        ? 'D'
        : 'H';
  }

  /// Deterministic SHA-256 digest over schedule slots and [shareRooms].
  /// Strips room values prior to hashing whenever `shareRooms == false`.
  static String computeSlotsHash(List<DuoSlot> slots, bool shareRooms) {
    final normalized = [
      for (final s in slots) shareRooms ? s : s.stripRoom(),
    ]..sort((a, b) {
        var c = a.weekday.compareTo(b.weekday);
        if (c != 0) return c;
        c = a.startMin.compareTo(b.startMin);
        if (c != 0) return c;
        c = a.endMin.compareTo(b.endMin);
        if (c != 0) return c;
        c = a.label.compareTo(b.label);
        if (c != 0) return c;
        c = (a.isLab ? 1 : 0).compareTo(b.isLab ? 1 : 0);
        if (c != 0) return c;
        return (a.room ?? '').compareTo(b.room ?? '');
      });
    final payload = {
      'shareRooms': shareRooms,
      'slots': [
        for (final s in normalized) s.toJson(stripRoomValue: !shareRooms),
      ],
    };
    return sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  }

  /// Builds a privacy-sanitized [DuoMemberProfile] with up-to-date [slotsHash].
  /// Strictly strips any section whose corresponding [sharing] flag is `false`
  /// so unshared data is never stored in memory payloads or Firestore.
  factory DuoMemberProfile.build({
    required String userKey,
    required String nickname,
    required String stayMode,
    required bool shareRooms,
    required List<DuoSlot> rawSlots,
    int? cutoffMin,
    DateTime? updatedAt,
    DuoSharingPrefs sharing = const DuoSharingPrefs(),
    DuoAttendanceSummary? attendanceSummary,
    DuoMarksSummary? marksSummary,
    DuoDatesheetSummary? datesheetSummary,
  }) {
    final sanitized = sharing.schedule
        ? [
            for (final s in rawSlots)
              if (s.weekday >= 1 && s.weekday <= 6 && s.endMin > s.startMin)
                (shareRooms ? s : s.stripRoom()),
          ].take(60).toList()
        : const <DuoSlot>[];
    final safeCutoff = cutoffMin?.clamp(0, 1439);
    final hash = computeSlotsHash(sanitized, shareRooms && sharing.schedule);
    return DuoMemberProfile(
      userKey: userKey,
      nickname: normalizeNickname(nickname),
      stayMode: normalizeStayMode(stayMode),
      cutoffMin: safeCutoff,
      shareRooms: shareRooms && sharing.schedule,
      slotsHash: hash,
      slots: sanitized,
      updatedAt: updatedAt,
      sharing: sharing,
      attendanceSummary: sharing.attendance ? attendanceSummary : null,
      marksSummary: sharing.marks ? marksSummary : null,
      datesheetSummary: sharing.datesheet ? datesheetSummary : null,
    );
  }

  /// Converts local CUIMS timetable entries into privacy-safe [DuoSlot]s.
  static List<DuoSlot> slotsFromTimetable(
    List<TimetableSlot> timetable, {
    required bool shareRooms,
  }) {
    final out = <DuoSlot>[];
    for (final s in timetable) {
      final converted = DuoSlot.fromTimetableSlot(s, shareRooms: shareRooms);
      if (converted != null) out.add(converted);
    }
    out.sort((a, b) {
      final c = a.weekday.compareTo(b.weekday);
      if (c != 0) return c;
      return a.startMin.compareTo(b.startMin);
    });
    return out.take(60).toList();
  }

  /// True if any synced field differs from [other] (gates Firestore writes).
  bool hasMaterialDiff(DuoMemberProfile other) {
    if (slotsHash != other.slotsHash ||
        nickname != other.nickname ||
        stayMode != other.stayMode ||
        cutoffMin != other.cutoffMin ||
        shareRooms != other.shareRooms ||
        sharing != other.sharing) {
      return true;
    }
    return jsonEncode(attendanceSummary?.toJson()) !=
            jsonEncode(other.attendanceSummary?.toJson()) ||
        jsonEncode(marksSummary?.toJson()) !=
            jsonEncode(other.marksSummary?.toJson()) ||
        jsonEncode(datesheetSummary?.toJson()) !=
            jsonEncode(other.datesheetSummary?.toJson());
  }

  Map<String, dynamic> toCacheJson() => {
        'userKey': userKey,
        'nickname': nickname,
        'stayMode': stayMode,
        'cutoffMin': cutoffMin,
        'shareRooms': shareRooms,
        'slotsHash': slotsHash,
        'slots': [
          for (final s in slots) s.toJson(stripRoomValue: !shareRooms),
        ],
        'sharing': sharing.toJson(),
        if (sharing.attendance && attendanceSummary != null)
          'attendanceSummary': attendanceSummary!.toJson(),
        if (sharing.marks && marksSummary != null)
          'marksSummary': marksSummary!.toJson(),
        if (sharing.datesheet && datesheetSummary != null)
          'datesheetSummary': datesheetSummary!.toJson(),
        if (updatedAt != null) 'updatedAtIso': updatedAt!.toIso8601String(),
      };

  /// Firestore payload map matching `firestore.rules` `isValidMember` exactly.
  /// Strictly omits disabled optional summaries so unshared data is never stored.
  Map<String, dynamic> toFirestoreMap({required Object updatedAtValue}) => {
        'nickname': nickname,
        'stayMode': stayMode,
        'cutoffMin': cutoffMin,
        'shareRooms': shareRooms,
        'slotsHash': slotsHash,
        'slots': [
          for (final s in slots) s.toJson(stripRoomValue: !shareRooms),
        ],
        'updatedAt': updatedAtValue,
        'sharing': sharing.toJson(),
        if (sharing.attendance && attendanceSummary != null)
          'attendanceSummary': attendanceSummary!.toJson(),
        if (sharing.marks && marksSummary != null)
          'marksSummary': marksSummary!.toJson(),
        if (sharing.datesheet && datesheetSummary != null)
          'datesheetSummary': datesheetSummary!.toJson(),
      };

  factory DuoMemberProfile.fromMap(
    Map<String, dynamic> m, {
    required String userKey,
    DateTime? updatedAtOverride,
  }) {
    final sharing = m['sharing'] is Map
        ? DuoSharingPrefs.fromMap(
            Map<String, dynamic>.from(
              (m['sharing'] as Map).map((k, v) => MapEntry(k.toString(), v)),
            ),
          )
        : const DuoSharingPrefs();
    final shareRooms = sharing.schedule && m['shareRooms'] == true;
    final rawSlots = <DuoSlot>[];
    if (sharing.schedule && m['slots'] is List) {
      for (final entry in m['slots'] as List) {
        if (entry is Map) {
          final parsed = DuoSlot.fromJson(
            Map<String, dynamic>.from(
              entry.map((k, v) => MapEntry(k.toString(), v)),
            ),
          );
          rawSlots.add(shareRooms ? parsed : parsed.stripRoom());
        }
      }
    }
    final rawCutoff = m['cutoffMin'];
    int? cutoff;
    if (rawCutoff is int) {
      cutoff = rawCutoff.clamp(0, 1439);
    } else if (rawCutoff is num) {
      cutoff = rawCutoff.toInt().clamp(0, 1439);
    }
    DateTime? updatedAt = updatedAtOverride;
    if (updatedAt == null && m['updatedAtIso'] is String) {
      updatedAt = DateTime.tryParse(m['updatedAtIso'] as String);
    }
    final hash = m['slotsHash']?.toString().trim() ?? '';
    Map<String, dynamic>? asStringMap(Object? raw) => raw is Map
        ? Map<String, dynamic>.from(raw.map((k, v) => MapEntry(k.toString(), v)))
        : null;
    final attMap = asStringMap(m['attendanceSummary']);
    final marksMap = asStringMap(m['marksSummary']);
    final dsMap = asStringMap(m['datesheetSummary']);
    return DuoMemberProfile(
      userKey: userKey,
      nickname: normalizeNickname(m['nickname']?.toString() ?? 'Partner'),
      stayMode: normalizeStayMode(m['stayMode']?.toString() ?? 'H'),
      cutoffMin: cutoff,
      shareRooms: shareRooms,
      slotsHash: hash.length == 64 ? hash : computeSlotsHash(rawSlots, shareRooms),
      slots: rawSlots,
      updatedAt: updatedAt,
      sharing: sharing,
      attendanceSummary: (sharing.attendance && attMap != null)
          ? DuoAttendanceSummary.fromMap(attMap)
          : null,
      marksSummary: (sharing.marks && marksMap != null)
          ? DuoMarksSummary.fromMap(marksMap)
          : null,
      datesheetSummary: (sharing.datesheet && dsMap != null)
          ? DuoDatesheetSummary.fromMap(dsMap)
          : null,
    );
  }
}

enum PartnerPresenceKind {
  holiday,
  inClass,
  freeNow,
  doneForToday,
}

class PartnerStatus {
  const PartnerStatus({
    required this.kind,
    required this.headline,
    required this.isFree,
    this.subline,
    this.minutesUntilChange,
    this.workingSaturdayNote,
  });

  final PartnerPresenceKind kind;
  final String headline;
  final bool isFree;
  final String? subline;
  final int? minutesUntilChange;
  final String? workingSaturdayNote;
}

class CommonBreakWindow {
  const CommonBreakWindow({
    required this.startMin,
    required this.endMin,
    required this.isActiveNow,
    this.minutesUntilStart = 0,
    this.minutesRemaining = 0,
  });

  final int startMin;
  final int endMin;
  final bool isActiveNow;
  final int minutesUntilStart;
  final int minutesRemaining;

  int get durationMinutes => endMin - startMin;
}

class CommonBreaksResult {
  const CommonBreaksResult({
    required this.windows,
    this.nextMeetup,
    this.isHoliday = false,
    this.holidayTitle,
    this.workingSaturdayNote,
  });

  final List<CommonBreakWindow> windows;
  final CommonBreakWindow? nextMeetup;
  final bool isHoliday;
  final String? holidayTitle;
  final String? workingSaturdayNote;
}

class BunkTogetherSuggestion {
  const BunkTogetherSuggestion({
    required this.slot,
    required this.windowStartMin,
    required this.windowEndMin,
    required this.resultingGapMinutes,
    required this.extraMinutesGained,
    required this.isAttendanceSafe,
    required this.hasAttendanceData,
    required this.goalPercent,
    this.projectedPercent,
    this.subjectCode,
  });

  final DuoSlot slot;
  final int windowStartMin;
  final int windowEndMin;
  final int resultingGapMinutes;
  final int extraMinutesGained;
  final bool isAttendanceSafe;
  final bool hasAttendanceData;
  final double goalPercent;
  final double? projectedPercent;
  final String? subjectCode;
}

/// Pure-Dart Duo Mode v1 schedule, holiday, break, cutoff & bunk finder engine.
class DuoEngine {
  const DuoEngine._();

  static const int campusStartMin = 9 * 60; // 09:00
  static const int campusEndMin = 17 * 60 + 30; // 17:30
  static const int minBreakGapMin = 20;

  static String formatMinutes(int totalMinutes, {bool use24Hour = false}) {
    final safe = totalMinutes.clamp(0, 1439);
    final h24 = safe ~/ 60;
    final m = (safe % 60).toString().padLeft(2, '0');
    if (use24Hour) {
      return '${h24.toString().padLeft(2, '0')}:$m';
    }
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:$m $period';
  }

  static String formatDuration(int minutes) {
    final safe = minutes < 0 ? 0 : minutes;
    if (safe < 60) return '${safe}m';
    final h = safe ~/ 60;
    final m = safe % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  /// Resolves live partner status aware of Campus Holidays and Working Saturdays.
  static PartnerStatus resolvePartnerStatus(
    DateTime now,
    DuoMemberProfile partner, {
    AcademicCalendar? academicCalendar,
    bool use24Hour = false,
  }) {
    final cal = AcademicCalendarEngine(academicCalendar);
    final holiday = cal.holidayOn(now);
    if (holiday != null) {
      return PartnerStatus(
        kind: PartnerPresenceKind.holiday,
        headline: 'Campus Holiday · ${holiday.title}',
        subline: 'Free all day',
        isFree: true,
      );
    }

    final ws = cal.workingSaturdayFor(now);
    final wsNote = ws != null && ws.followsWeekdayName != null
        ? 'Working Saturday · Follows ${ws.followsWeekdayName}'
        : null;
    final effectiveWd = cal.effectiveTimetableWeekday(now);
    if (effectiveWd == null || effectiveWd < 1 || effectiveWd > 6) {
      return PartnerStatus(
        kind: PartnerPresenceKind.doneForToday,
        headline: 'Done for today',
        isFree: true,
        workingSaturdayNote: wsNote,
      );
    }

    final daySlots = partner.slots
        .where((s) => s.weekday == effectiveWd)
        .toList()
      ..sort((a, b) => a.startMin.compareTo(b.startMin));
    if (daySlots.isEmpty) {
      return PartnerStatus(
        kind: PartnerPresenceKind.doneForToday,
        headline: 'Done for today',
        isFree: true,
        workingSaturdayNote: wsNote,
      );
    }

    final nowMin = now.hour * 60 + now.minute;
    final active = daySlots
        .where((s) => s.startMin <= nowMin && s.endMin > nowMin)
        .firstOrNull;
    if (active != null) {
      final left = active.endMin - nowMin;
      final room = partner.shareRooms ? DuoSlot.cleanRoom(active.room) : null;
      final where = room != null ? 'In $room' : 'In class';
      return PartnerStatus(
        kind: PartnerPresenceKind.inClass,
        headline: '$where · Free in ${left}m',
        subline: active.label,
        isFree: false,
        minutesUntilChange: left,
        workingSaturdayNote: wsNote,
      );
    }

    final next = daySlots.where((s) => s.startMin > nowMin).firstOrNull;
    if (next != null) {
      final until = next.startMin - nowMin;
      return PartnerStatus(
        kind: PartnerPresenceKind.freeNow,
        headline: 'Free now · Next at ${formatMinutes(next.startMin, use24Hour: use24Hour)}',
        subline: next.label,
        isFree: true,
        minutesUntilChange: until,
        workingSaturdayNote: wsNote,
      );
    }

    return PartnerStatus(
      kind: PartnerPresenceKind.doneForToday,
      headline: 'Done for today',
      isFree: true,
      workingSaturdayNote: wsNote,
    );
  }

  static List<(int, int)> _mergeIntervals(List<(int, int)> intervals) {
    if (intervals.isEmpty) return const [];
    final sorted = [...intervals]..sort((a, b) => a.$1.compareTo(b.$1));
    final out = <(int, int)>[sorted.first];
    for (var i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      final prev = out.last;
      if (cur.$1 <= prev.$2) {
        if (cur.$2 > prev.$2) out[out.length - 1] = (prev.$1, cur.$2);
      } else {
        out.add(cur);
      }
    }
    return out;
  }

  static List<(int, int)> _freeWindowsForDay(
    List<DuoSlot> slotsA,
    List<DuoSlot> slotsB, {
    int rangeStart = campusStartMin,
    int rangeEnd = campusEndMin,
    int minGap = minBreakGapMin,
  }) {
    final busy = <(int, int)>[];
    for (final s in [...slotsA, ...slotsB]) {
      final start = s.startMin < rangeStart ? rangeStart : s.startMin;
      final end = s.endMin > rangeEnd ? rangeEnd : s.endMin;
      if (end > start) busy.add((start, end));
    }
    final merged = _mergeIntervals(busy);
    final free = <(int, int)>[];
    var cursor = rangeStart;
    for (final b in merged) {
      if (b.$1 - cursor >= minGap) {
        free.add((cursor, b.$1));
      }
      if (b.$2 > cursor) cursor = b.$2;
    }
    if (rangeEnd - cursor >= minGap) {
      free.add((cursor, rangeEnd));
    }
    return free;
  }

  /// Computes overlapping free windows today within `09:00–17:30` (min `20m`).
  static CommonBreaksResult computeCommonBreaks(
    DateTime now,
    List<DuoSlot> mySlots,
    List<DuoSlot> partnerSlots, {
    AcademicCalendar? academicCalendar,
  }) {
    final cal = AcademicCalendarEngine(academicCalendar);
    final nowMin = now.hour * 60 + now.minute;
    final holiday = cal.holidayOn(now);
    if (holiday != null) {
      final isActive = nowMin >= campusStartMin && nowMin < campusEndMin;
      final isUpcoming = nowMin < campusStartMin;
      final win = CommonBreakWindow(
        startMin: campusStartMin,
        endMin: campusEndMin,
        isActiveNow: isActive,
        minutesUntilStart: isUpcoming ? (campusStartMin - nowMin) : 0,
        minutesRemaining: isActive ? (campusEndMin - nowMin) : 0,
      );
      return CommonBreaksResult(
        windows: [win],
        nextMeetup: (isActive || isUpcoming) ? win : null,
        isHoliday: true,
        holidayTitle: holiday.title,
      );
    }

    final ws = cal.workingSaturdayFor(now);
    final wsNote = ws != null && ws.followsWeekdayName != null
        ? 'Working Saturday · Follows ${ws.followsWeekdayName}'
        : null;
    final effectiveWd = cal.effectiveTimetableWeekday(now);
    if (effectiveWd == null || effectiveWd < 1 || effectiveWd > 6) {
      return CommonBreaksResult(
        windows: const [],
        workingSaturdayNote: wsNote,
      );
    }

    final mineToday = mySlots.where((s) => s.weekday == effectiveWd).toList();
    final theirsToday =
        partnerSlots.where((s) => s.weekday == effectiveWd).toList();
    final freeRanges = _freeWindowsForDay(mineToday, theirsToday);

    final windows = <CommonBreakWindow>[];
    CommonBreakWindow? nextMeetup;
    for (final (s, e) in freeRanges) {
      final isActive = nowMin >= s && nowMin < e;
      final isFuture = s > nowMin;
      final w = CommonBreakWindow(
        startMin: s,
        endMin: e,
        isActiveNow: isActive,
        minutesUntilStart: isFuture ? (s - nowMin) : 0,
        minutesRemaining: isActive ? (e - nowMin) : 0,
      );
      windows.add(w);
      nextMeetup ??= (isActive || isFuture) ? w : null;
    }

    return CommonBreaksResult(
      windows: windows,
      nextMeetup: nextMeetup,
      workingSaturdayNote: wsNote,
    );
  }

  static SubjectAttendance? _matchAttendance(
    DuoSlot slot,
    List<SubjectAttendance> subjects,
  ) {
    final target = slot.label.trim().toLowerCase();
    if (target.isEmpty || subjects.isEmpty) return null;
    for (final s in subjects) {
      final name = s.subjectName.trim().toLowerCase();
      final code = s.subjectCode.trim().toLowerCase();
      if (name == target || code == target) return s;
    }
    for (final s in subjects) {
      final name = s.subjectName.trim().toLowerCase();
      if (name.startsWith(target) || target.startsWith(name)) return s;
    }
    return null;
  }

  /// Evaluates skipping 1 non-lab lecture (or labs if [includeLabs] is true)
  /// adjacent to or overlapping partner free time to maximize uninterrupted
  /// common break duration on [targetWeekday] (`1=Mon..6=Sat`).
  static BunkTogetherSuggestion? findBestBunkTogether({
    required int targetWeekday,
    required List<DuoSlot> mySlots,
    required List<DuoSlot> partnerSlots,
    required List<SubjectAttendance> myAttendance,
    bool includeLabs = false,
    double targetPercent = 75.0,
  }) {
    final mineDay = mySlots
        .where((s) => s.weekday == targetWeekday)
        .toList()
      ..sort((a, b) => a.startMin.compareTo(b.startMin));
    final partnerDay = partnerSlots
        .where((s) => s.weekday == targetWeekday)
        .toList()
      ..sort((a, b) => a.startMin.compareTo(b.startMin));
    if (mineDay.isEmpty) return null;

    final baselineWindows = _freeWindowsForDay(mineDay, partnerDay);
    final partnerFreeRanges = _freeWindowsForDay(const [], partnerDay, minGap: 1);

    BunkTogetherSuggestion? best;
    for (var i = 0; i < mineDay.length; i++) {
      final candidate = mineDay[i];
      if (candidate.isLab && !includeLabs) continue;

      final cStart = candidate.startMin.clamp(campusStartMin, campusEndMin);
      final cEnd = candidate.endMin.clamp(campusStartMin, campusEndMin);
      if (cEnd <= cStart) continue;

      // Require partner to be free during or adjacent to this lecture.
      final overlapsPartnerFree = partnerFreeRanges.any(
        (pf) => pf.$1 < cEnd && pf.$2 > cStart,
      );
      if (!overlapsPartnerFree) continue;

      final withoutCandidate = [
        for (var j = 0; j < mineDay.length; j++)
          if (j != i) mineDay[j],
      ];
      final nextWindows = _freeWindowsForDay(withoutCandidate, partnerDay);
      if (nextWindows.isEmpty) continue;

      // Find the resulting uninterrupted common window covering this skipped slot.
      (int, int)? covering;
      for (final w in nextWindows) {
        if (w.$1 < cEnd && w.$2 > cStart) {
          covering = w;
          break;
        }
      }
      if (covering == null) continue;

      final gapMins = covering.$2 - covering.$1;
      var baselineOverlap = 0;
      for (final bw in baselineWindows) {
        final s = bw.$1 > covering.$1 ? bw.$1 : covering.$1;
        final e = bw.$2 < covering.$2 ? bw.$2 : covering.$2;
        if (e > s) baselineOverlap += e - s;
      }
      final extraGained = gapMins - baselineOverlap;
      if (extraGained <= 0) continue;

      final att = _matchAttendance(candidate, myAttendance);
      final hasAtt = att != null && att.delivered > 0;
      final projected = hasAtt
          ? (att.effectiveAttended / (att.delivered + 1)) * 100.0
          : null;
      final safe = !hasAtt || projected! >= targetPercent;

      final suggestion = BunkTogetherSuggestion(
        slot: candidate,
        windowStartMin: covering.$1,
        windowEndMin: covering.$2,
        resultingGapMinutes: gapMins,
        extraMinutesGained: extraGained,
        isAttendanceSafe: safe,
        hasAttendanceData: hasAtt,
        goalPercent: targetPercent,
        projectedPercent: projected,
        subjectCode: att?.subjectCode,
      );

      if (best == null) {
        best = suggestion;
      } else {
        final cmpGap =
            suggestion.resultingGapMinutes.compareTo(best.resultingGapMinutes);
        if (cmpGap > 0) {
          best = suggestion;
        } else if (cmpGap == 0) {
          if (suggestion.isAttendanceSafe && !best.isAttendanceSafe) {
            best = suggestion;
          } else if (suggestion.isAttendanceSafe == best.isAttendanceSafe &&
              suggestion.extraMinutesGained > best.extraMinutesGained) {
            best = suggestion;
          }
        }
      }
    }
    return best;
  }
}
