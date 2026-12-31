import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:portal_engine/portal_engine.dart';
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
  factory DuoMemberProfile.build({
    required String userKey,
    required String nickname,
    required String stayMode,
    required bool shareRooms,
    required List<DuoSlot> rawSlots,
    int? cutoffMin,
    DateTime? updatedAt,
  }) {
    final sanitized = [
      for (final s in rawSlots)
        if (s.weekday >= 1 && s.weekday <= 6 && s.endMin > s.startMin)
          (shareRooms ? s : s.stripRoom()),
    ].take(60).toList();
    final safeCutoff = cutoffMin?.clamp(0, 1439);
    final hash = computeSlotsHash(sanitized, shareRooms);
    return DuoMemberProfile(
      userKey: userKey,
      nickname: normalizeNickname(nickname),
      stayMode: normalizeStayMode(stayMode),
      cutoffMin: safeCutoff,
      shareRooms: shareRooms,
      slotsHash: hash,
      slots: sanitized,
      updatedAt: updatedAt,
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
  bool hasMaterialDiff(DuoMemberProfile other) =>
      slotsHash != other.slotsHash ||
      nickname != other.nickname ||
      stayMode != other.stayMode ||
      cutoffMin != other.cutoffMin ||
      shareRooms != other.shareRooms;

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
        if (updatedAt != null) 'updatedAtIso': updatedAt!.toIso8601String(),
      };

  /// Firestore payload map matching `firestore.rules` `isValidMember` exactly.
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
      };

  factory DuoMemberProfile.fromMap(
    Map<String, dynamic> m, {
    required String userKey,
    DateTime? updatedAtOverride,
  }) {
    final shareRooms = m['shareRooms'] == true;
    final rawSlots = <DuoSlot>[];
    if (m['slots'] is List) {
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
    return DuoMemberProfile(
      userKey: userKey,
      nickname: normalizeNickname(m['nickname']?.toString() ?? 'Partner'),
      stayMode: normalizeStayMode(m['stayMode']?.toString() ?? 'H'),
      cutoffMin: cutoff,
      shareRooms: shareRooms,
      slotsHash: hash.length == 64 ? hash : computeSlotsHash(rawSlots, shareRooms),
      slots: rawSlots,
      updatedAt: updatedAt,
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

class TimeLeftTodayResult {
  const TimeLeftTodayResult({
    required this.effectiveCutoffMin,
    required this.remainingMinutes,
    required this.source,
  });

  final int effectiveCutoffMin;
  final int remainingMinutes;
  /// One of `'mine'`, `'partner'`, or `'both'`.
  final String source;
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

  /// Computes remaining time today before `min(myCutoffMin, partnerCutoffMin)`.
  static TimeLeftTodayResult? computeTimeLeftToday(
    DateTime now,
    int? myCutoffMin,
    int? partnerCutoffMin,
  ) {
    if (myCutoffMin == null && partnerCutoffMin == null) return null;
    final int eff;
    final String source;
    if (myCutoffMin != null && partnerCutoffMin != null) {
      if (myCutoffMin < partnerCutoffMin) {
        eff = myCutoffMin;
        source = 'mine';
      } else if (partnerCutoffMin < myCutoffMin) {
        eff = partnerCutoffMin;
        source = 'partner';
      } else {
        eff = myCutoffMin;
        source = 'both';
      }
    } else if (myCutoffMin != null) {
      eff = myCutoffMin;
      source = 'mine';
    } else {
      eff = partnerCutoffMin!;
      source = 'partner';
    }
    final nowMin = now.hour * 60 + now.minute;
    final remaining = eff - nowMin;
    if (remaining <= 0) return null;
    return TimeLeftTodayResult(
      effectiveCutoffMin: eff,
      remainingMinutes: remaining,
      source: source,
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
