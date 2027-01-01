import 'dart:convert';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../features/attendance/attendance_helpers.dart';
import '../../features/campus/datesheet_helpers.dart';
import '../../features/mess/mess_menu_models.dart';
import '../../features/mess/mess_pass_helpers.dart';
import '../../features/timetable/timetable_helpers.dart';
import 'academic_calendar_engine.dart';
import 'duo_engine.dart';
import 'duo_service.dart';

/// Pure-Dart precomputed snapshot serializer for native iOS WidgetKit and
/// Android AppWidgets. Emits a compact, self-contained JSON payload so widgets
/// advance automatically across classes, exams, meals, and day rollovers
/// offline without launching Flutter.
class WidgetSnapshotBuilder {
  const WidgetSnapshotBuilder._();

  static const int schemaVersion = 1;
  static const int rollingDays = 7;
  static const int examWindowHours = 72;
  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _monthShort = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Returns a minimal signed-out payload containing zero student data.
  static Map<String, dynamic> buildSignedOutMap({DateTime? now}) {
    final ts = now ?? DateTime.now();
    return {
      'schemaVersion': schemaVersion,
      'signedIn': false,
      'updatedAtEpochMs': ts.millisecondsSinceEpoch,
    };
  }

  static String buildSignedOutJson({DateTime? now}) =>
      jsonEncode(buildSignedOutMap(now: now));

  static String dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _hhmm(int totalMinutes) {
    final clamped = totalMinutes.clamp(0, 23 * 60 + 59);
    final h = (clamped ~/ 60).toString().padLeft(2, '0');
    final m = (clamped % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String _fmtMin(int totalMinutes, {required bool use24Hour}) =>
      formatClassTime('$totalMinutes', use24Hour: use24Hour);

  static String _fmtMealRange(
    int startMin,
    int endMin, {
    required bool use24Hour,
  }) {
    final samePeriod =
        !use24Hour && (startMin ~/ 60 >= 12) == (endMin ~/ 60 >= 12);
    final start = formatClassTime(
      '$startMin',
      use24Hour: use24Hour,
      includePeriod: !samePeriod,
    );
    final end = formatClassTime('$endMin', use24Hour: use24Hour);
    return '$start – $end';
  }

  static int _parseMealStartEnd(String raw) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (m == null) return -1;
    final h = int.tryParse(m.group(1)!);
    final min = int.tryParse(m.group(2)!);
    if (h == null || min == null || h < 0 || h > 23 || min < 0 || min > 59) {
      return -1;
    }
    return h * 60 + min;
  }

  /// Resolves the dish text filtered to the student's hostel preference
  /// (`boys` / `girls`). Falls back cleanly to unified text when not split.
  static String filterMealDishes(MealMenuItem item, String stayMode) {
    if (item.isEmpty) return '';
    if (!item.isSplit) return item.singleLineSummary;
    final mode = stayMode.trim().toLowerCase();
    if (mode == 'girls') return item.girls!.trim();
    if (mode == 'boys') return item.boys!.trim();
    return item.singleLineSummary;
  }

  /// Builds the full compact JSON payload for [snapshot] at [now].
  static String buildJson({
    required AcademicSnapshot? snapshot,
    required AppPreferences prefs,
    WeeklyMessMenu? messMenu,
    AcademicCalendar? academicCalendar,
    List<String> importantMessages = const [],
    DuoLinkState? duoState,
    DateTime? now,
  }) =>
      jsonEncode(
        buildMap(
          snapshot: snapshot,
          prefs: prefs,
          messMenu: messMenu,
          academicCalendar: academicCalendar,
          importantMessages: importantMessages,
          duoState: duoState,
          now: now,
        ),
      );

  static Map<String, dynamic> buildMap({
    required AcademicSnapshot? snapshot,
    required AppPreferences prefs,
    WeeklyMessMenu? messMenu,
    AcademicCalendar? academicCalendar,
    List<String> importantMessages = const [],
    DuoLinkState? duoState,
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();
    if (snapshot == null) {
      return buildSignedOutMap(now: ts);
    }

    final use24 = prefs.use24HourTime;
    final hideValues = prefs.hideCgpa;
    final globalGoal = prefs.targetAttendance.round();
    final stayMode = prefs.stayMode.trim().toLowerCase();

    // 1. Attendance summary (redacted when privacy masking is enabled).
    final visibleAttendance = snapshot.attendance
        .where((s) => !prefs.hiddenSubjectCodes.contains(s.subjectCode))
        .toList();
    var totalDelivered = 0;
    var totalEffective = 0;
    var safeCount = 0;
    var shortCount = 0;
    for (final s in visibleAttendance) {
      if (s.delivered <= 0) continue;
      totalDelivered += s.delivered;
      totalEffective += s.effectiveAttended;
      final subjGoal = effectiveGoalPercentForSubject(prefs, s.subjectCode);
      if (s.percentage >= subjGoal) {
        safeCount++;
      } else {
        shortCount++;
      }
    }
    final hasClasses = totalDelivered > 0;
    final overallPct =
        hasClasses ? (totalEffective / totalDelivered) * 100.0 : 0.0;

    final attendanceMap = <String, dynamic>{
      'hasClasses': hasClasses,
      'totalSubjects': visibleAttendance.length,
      'goalPercent': globalGoal,
      'privacyMasked': hideValues,
      // Omit exact counts & percentages from shared storage while masked.
      'overallPercent': (!hasClasses || hideValues)
          ? null
          : double.parse(overallPct.toStringAsFixed(1)),
      'overallRounded': (!hasClasses || hideValues) ? null : overallPct.round(),
      'overallLabel': !hasClasses
          ? '0%'
          : (hideValues ? '••%' : '${overallPct.round()}%'),
      'safeCount': (!hasClasses || hideValues) ? 0 : safeCount,
      'shortCount': (!hasClasses || hideValues) ? 0 : shortCount,
    };

    // 2. Schedule timeline (7 concrete rolling days + weeklyByDay fallback).
    final weeklyByDay = <String, List<Map<String, dynamic>>>{};
    for (final day in _dayShort) {
      final raw = snapshot.timetable
          .where((s) => s.dayOfWeek == day)
          .toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      if (raw.isEmpty) continue;
      weeklyByDay[day] = [
        for (final slot in raw)
          _serializeWeeklySlot(
            slot,
            snapshot.attendance,
            prefs,
            use24Hour: use24,
            hideValues: hideValues,
          ),
      ];
    }

    final calendarEngine = AcademicCalendarEngine(academicCalendar);
    final scheduleDays = <String, List<Map<String, dynamic>>>{};
    final holidaysMap = <String, String>{};
    final workingSaturdaysMap = <String, String>{};
    final baseDay = DateTime(ts.year, ts.month, ts.day);
    for (var offset = 0; offset < rollingDays; offset++) {
      final dt = baseDay.add(Duration(days: offset));
      final dk = dateKey(dt);
      final holiday = calendarEngine.holidayOn(dt);
      if (holiday != null) {
        holidaysMap[dk] = holiday.title;
        scheduleDays[dk] = const [];
        continue;
      }
      final workingSat = calendarEngine.workingSaturdayFor(dt);
      final effectiveWeekday = calendarEngine.effectiveTimetableWeekday(dt);
      if (workingSat != null && workingSat.followsWeekdayName != null) {
        workingSaturdaysMap[dk] =
            'Working Saturday · Follows ${workingSat.followsWeekdayName}';
      }
      final dayName = effectiveWeekday != null &&
              effectiveWeekday >= 1 &&
              effectiveWeekday <= 7
          ? _dayShort[effectiveWeekday - 1]
          : _dayShort[dt.weekday - 1];
      final raw = snapshot.timetable
          .where((s) => s.dayOfWeek == dayName)
          .toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      if (raw.isEmpty) {
        scheduleDays[dk] = const [];
        continue;
      }
      scheduleDays[dk] = [
        for (final slot in raw)
          _serializeDatedSlot(
            dt,
            slot,
            snapshot.attendance,
            prefs,
            use24Hour: use24,
            hideValues: hideValues,
          ),
      ];
    }

    // 3. Upcoming exams (ascending, with silent multi-signal room matching).
    final roomMatches = matchExamRooms(snapshot.dateSheet, importantMessages);
    final exams = <Map<String, dynamic>>[];
    final parsedExams = <(DateTime, ExamScheduleEntry)>[];
    for (final entry in snapshot.dateSheet) {
      final start = parseExamStartDateTime(entry);
      if (start == null) continue;
      // Keep exams ending after now - 10 min buffer, up to 45 days ahead.
      final end = start.add(const Duration(hours: 3));
      if (end.isBefore(ts.subtract(const Duration(minutes: 10)))) continue;
      if (start.isAfter(ts.add(const Duration(days: 45)))) continue;
      parsedExams.add((start, entry));
    }
    parsedExams.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (start, entry) in parsedExams.take(12)) {
      final end = start.add(const Duration(hours: 3));
      final match = roomMatches[examMatchKey(entry)];
      final rawBlock = match != null && match.block.isNotEmpty
          ? match.block
          : formatExamBlock(entry.room);
      final cleanBlock = rawBlock.replaceFirst(
        RegExp(r'^Block\s+', caseSensitive: false),
        '',
      );
      final rawSlot = examSlotLabel(entry.seatNo);
      final cleanSlot = rawSlot.replaceFirst(
        RegExp(r'^Slot\s+', caseSensitive: false),
        '',
      );
      final stageInfo = parseExamStageBadge(entry.category);
      final timeLabel = _fmtMin(
        start.hour * 60 + start.minute,
        use24Hour: use24,
      );
      final dateLabel = '${_monthShort[start.month - 1]} ${start.day}';
      exams.add({
        'subject': formatExamTitleCase(entry.subjectName),
        'code': entry.subjectCode.trim(),
        'startEpochMs': start.millisecondsSinceEpoch,
        'endEpochMs': end.millisecondsSinceEpoch,
        'dateKey': dateKey(start),
        'dateLabel': dateLabel,
        'timeLabel': timeLabel,
        'mode': examModeLabel(entry),
        'block': cleanBlock,
        'slot': cleanSlot,
        'room': match?.roomChipLabel ?? '',
        'stage': stageInfo.stage,
      });
    }

    // 4. Mess menu timeline (today + tomorrow + next 5 days, filtered to stayMode).
    final hasHostelMess = !prefs.isDayScholar &&
        (stayMode == 'boys' ||
            stayMode == 'girls' ||
            snapshot.hostel?.isAllocated == true ||
            (snapshot.hostel?.messName.trim().isNotEmpty ?? false));
    final messDays = <String, List<Map<String, dynamic>>>{};
    if (hasHostelMess && messMenu != null && messMenu.isValid) {
      for (var offset = 0; offset < rollingDays; offset++) {
        final dt = baseDay.add(Duration(days: offset));
        final dayMenu = messMenu.dayForDate(dt);
        if (dayMenu == null) continue;
        final mealDefs = _mealWindowsForDate(dt, messMenu);
        final list = <Map<String, dynamic>>[];
        for (final def in mealDefs) {
          final item = dayMenu.mealByKey(def.key);
          final dishes = filterMealDishes(item, stayMode);
          if (dishes.isEmpty) continue;
          final startDt = dt.add(Duration(minutes: def.startMin));
          final endDt = dt.add(Duration(minutes: def.endMin));
          list.add({
            'key': def.key,
            'name': def.name,
            'startEpochMs': startDt.millisecondsSinceEpoch,
            'endEpochMs': endDt.millisecondsSinceEpoch,
            'startLabel': _fmtMin(def.startMin, use24Hour: use24),
            'endLabel': _fmtMin(def.endMin, use24Hour: use24),
            'windowLabel': _fmtMealRange(
              def.startMin,
              def.endMin,
              use24Hour: use24,
            ),
            'dishes': dishes,
            'isSplit': item.isSplit,
          });
        }
        messDays[dateKey(dt)] = list;
      }
    }

    return {
      'schemaVersion': schemaVersion,
      'signedIn': true,
      'updatedAtEpochMs': ts.millisecondsSinceEpoch,
      'use24Hour': use24,
      'privacyMasked': hideValues,
      'isDayScholar': prefs.isDayScholar,
      'stayMode': stayMode,
      'goalPercent': globalGoal,
      'examWindowHours': examWindowHours,
      'attendance': attendanceMap,
      'schedule': {
        'days': scheduleDays,
        'weeklyByDay': weeklyByDay,
        if (holidaysMap.isNotEmpty) 'holidays': holidaysMap,
        if (workingSaturdaysMap.isNotEmpty)
          'workingSaturdays': workingSaturdaysMap,
      },
      'exams': exams,
      'mess': {
        'available': hasHostelMess && messDays.isNotEmpty,
        'isDayScholar': prefs.isDayScholar,
        'stayMode': stayMode,
        'days': messDays,
      },
      'duo': _buildDuoWidgetMap(
        duoState: duoState,
        academicCalendar: academicCalendar,
        use24Hour: use24,
        now: ts,
      ),
    };
  }

  static Map<String, dynamic> _buildDuoWidgetMap({
    required DuoLinkState? duoState,
    required AcademicCalendar? academicCalendar,
    required bool use24Hour,
    required DateTime now,
  }) {
    if (duoState == null || !duoState.isPaired || duoState.partnerProfile == null) {
      return {
        'isPaired': false,
        'partnerName': '',
        'statusLine': 'Pair with a friend in Unify',
        'nextFreeLine': '',
        'isFreeNow': false,
        'pingText': null,
        'pingAt': null,
        'focusEndAt': null,
        'focusLabel': null,
        'updatedAt': now.toUtc().toIso8601String(),
      };
    }
    final partner = duoState.partnerProfile!;
    final status = DuoEngine.resolvePartnerStatus(
      now,
      partner,
      academicCalendar: academicCalendar,
      use24Hour: use24Hour,
    );
    final freshPing = duoState.activeIncomingPingAt(now);
    final focusEnd = duoState.focusSession?.focusEndAt(now);
    return {
      'isPaired': true,
      'partnerName': partner.nickname,
      'statusLine': partner.sharing.schedule ? status.headline : 'Schedule hidden',
      'nextFreeLine': partner.sharing.schedule ? status.subline : '',
      'isFreeNow': partner.sharing.schedule && status.isFree,
      'pingText': freshPing?.displayText,
      'pingAt': freshPing?.sentAt.toUtc().toIso8601String(),
      'focusEndAt': focusEnd?.toUtc().toIso8601String(),
      'focusLabel': focusEnd != null ? duoState.focusSession?.label : null,
      'updatedAt': now.toUtc().toIso8601String(),
    };
  }

  static Map<String, dynamic> _serializeWeeklySlot(
    TimetableSlot slot,
    List<SubjectAttendance> attendance,
    AppPreferences prefs, {
    required bool use24Hour,
    required bool hideValues,
  }) {
    final att = matchAttendanceForSlot(slot, attendance);
    final goal = att != null
        ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
        : prefs.targetAttendance;
    final hasAtt = att != null && att.delivered > 0;
    return {
      'subject': slot.subjectName.trim(),
      'code': slot.subjectCode.trim(),
      'room': slot.room.trim(),
      'startMinutes': slot.startMinutes,
      'endMinutes': slot.endMinutes,
      'startHHmm': _hhmm(slot.startMinutes),
      'endHHmm': _hhmm(slot.endMinutes),
      'startLabel': _fmtMin(slot.startMinutes, use24Hour: use24Hour),
      'endLabel': _fmtMin(slot.endMinutes, use24Hour: use24Hour),
      'sessionType': slot.sessionType.trim().toUpperCase(),
      'attendancePercent': (hasAtt && !hideValues) ? att.percentage.round() : null,
      'isShort': (hasAtt && !hideValues) ? att.percentage < goal : false,
    };
  }

  static Map<String, dynamic> _serializeDatedSlot(
    DateTime baseDay,
    TimetableSlot slot,
    List<SubjectAttendance> attendance,
    AppPreferences prefs, {
    required bool use24Hour,
    required bool hideValues,
  }) {
    final map = _serializeWeeklySlot(
      slot,
      attendance,
      prefs,
      use24Hour: use24Hour,
      hideValues: hideValues,
    );
    final startDt = baseDay.add(Duration(minutes: slot.startMinutes));
    final endDt = baseDay.add(Duration(minutes: slot.endMinutes));
    map['startEpochMs'] = startDt.millisecondsSinceEpoch;
    map['endEpochMs'] = endDt.millisecondsSinceEpoch;
    return map;
  }

  static List<({String key, String name, int startMin, int endMin})>
      _mealWindowsForDate(DateTime date, WeeklyMessMenu menu) {
    const defaults = [
      (key: 'breakfast', name: 'Breakfast', startMin: 450, endMin: 570),
      (key: 'lunch', name: 'Lunch', startMin: 720, endMin: 870),
      (key: 'snacks', name: 'Snacks', startMin: 990, endMin: 1080),
      (key: 'dinner', name: 'Dinner', startMin: 1170, endMin: 1290),
    ];
    final weekdayIdx = (date.weekday - 1).clamp(0, 6);
    return [
      for (final def in defaults)
        () {
          final ov = menu.timingForDay(def.key, weekdayIdx);
          if (ov == null || !ov.isValid) return def;
          final s = _parseMealStartEnd(ov.start);
          final e = _parseMealStartEnd(ov.end);
          if (s < 0 || e <= s) return def;
          return (key: def.key, name: def.name, startMin: s, endMin: e);
        }(),
    ];
  }

  /// Resolves today's/tomorrow's meal window helper used by tests & previews.
  static MealWindowStatus resolvePreviewMealWindow(
    DateTime now, {
    required bool use24Hour,
    WeeklyMessMenu? messMenu,
  }) =>
      resolveActiveMealWindow(now, use24Hour: use24Hour, messMenu: messMenu);
}
