import 'package:intl/intl.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../attendance/attendance_helpers.dart';
import '../mess/mess_menu_models.dart';
import '../mess/mess_pass_helpers.dart';
import '../timetable/timetable_helpers.dart';

enum HomeContextMode { exam, classHours, meal, dayBrief }

enum HomeAccentTone { red, blue, orange, green, indigo, neutral }

enum HomeDockedAction { none, qr, classDetail, timetable, datesheet }

class HomeDockedStrip {
  const HomeDockedStrip({
    required this.text,
    this.attendancePercent,
    this.attendanceTone = HomeAccentTone.neutral,
    this.action = HomeDockedAction.none,
    this.actionLabel,
    this.slot,
  });

  final String text;
  final int? attendancePercent;
  final HomeAccentTone attendanceTone;
  final HomeDockedAction action;
  final String? actionLabel;
  final MergedTimetableSlot? slot;
}

class HomeHeroCardData {
  const HomeHeroCardData({
    required this.mode,
    required this.kicker,
    required this.badgeLabel,
    required this.accentTone,
    required this.title,
    required this.subtitle,
    this.rightBadgeLabel,
    this.rightBadgeTone = HomeAccentTone.neutral,
    this.progress,
    this.showOpenQrButton = false,
    this.slot,
    this.attendance,
    this.goalPercent,
    this.dockedStrip,
    this.mealMenuItem,
  });

  final HomeContextMode mode;
  final String kicker;
  final String badgeLabel;
  final HomeAccentTone accentTone;
  final String title;
  final String subtitle;
  final String? rightBadgeLabel;
  final HomeAccentTone rightBadgeTone;
  final double? progress;
  final bool showOpenQrButton;
  final MergedTimetableSlot? slot;
  final SubjectAttendance? attendance;
  final double? goalPercent;
  final HomeDockedStrip? dockedStrip;
  final MealMenuItem? mealMenuItem;
}

/// Pure-Dart priority resolver for the adaptive time-aware `Home` hero card stack.
/// Priority order:
/// 1. Exam Mode (today or `<= 72h`)
/// 2. Class Mode (live now or starting within `<= 60m`)
/// 3. Meal Mode (hosteller only, active meal window, no class currently running)
/// 4. Morning Briefing / Off-Hours (`dayBrief`)
class HomeContextResolver {
  const HomeContextResolver._();

  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static String _fmtCountdown(int totalMinutes) {
    final safe = totalMinutes < 0 ? 0 : totalMinutes;
    if (safe < 60) return '${safe}m';
    final d = safe ~/ 1440;
    final h = (safe % 1440) ~/ 60;
    final m = safe % 60;
    if (d > 0) return h > 0 ? '${d}d ${h}h' : '${d}d';
    return m > 0 ? '${h}h ${m}m' : '${h}h';
  }

  static HomeAccentTone _toneForAttendance(
    SubjectAttendance? att,
    double goal,
  ) {
    if (att == null || att.delivered <= 0) return HomeAccentTone.neutral;
    if (att.percentage < goal) return HomeAccentTone.red;
    final skip = AttendancePredictor.safeToSkip(
      effectiveAttended: att.effectiveAttended,
      delivered: att.delivered,
      targetPercent: goal,
    );
    return skip == 0 ? HomeAccentTone.orange : HomeAccentTone.green;
  }

  static String? _statusPillForAttendance(
    SubjectAttendance? att,
    double goal, {
    bool includeAdvice = false,
  }) {
    if (att == null || att.delivered <= 0) return null;
    final pct = att.percentage.round();
    if (!includeAdvice) return '$pct%';
    if (att.percentage < goal) return "$pct% · Don't miss";
    final skip = AttendancePredictor.safeToSkip(
      effectiveAttended: att.effectiveAttended,
      delivered: att.delivered,
      targetPercent: goal,
    );
    if (skip == 0) return '$pct% · At goal';
    return '$pct%';
  }

  static const _monthNames = <String, int>{
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
  };

  /// Parses CUIMS exam date strings (`"10 Dec 2026"`, `"08 Dec\n2026"`,
  /// `"28 November 2026"`, `dd-MM-yyyy`, `dd/MM/yyyy`, ISO `yyyy-MM-dd`)
  /// stripping `\r`, `\n`, `\t`, and `\u00A0`, then combines with `timeSlot`.
  static DateTime? parseExamStart(ExamScheduleEntry e) {
    final rawDate = e.date
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (rawDate.isEmpty ||
        rawDate.toUpperCase() == 'TBA' ||
        rawDate == '-' ||
        rawDate == '--') {
      return null;
    }

    DateTime? base = DateTime.tryParse(rawDate);
    if (base == null) {
      // Match "10 Dec 2026" / "8 December 2026" / "10-Dec-2026"
      final textMonth = RegExp(
        r'^(\d{1,2})[\s\-/]+([A-Za-z]{3,9})[\s,\-/]+(\d{4})$',
        caseSensitive: false,
      ).firstMatch(rawDate);
      if (textMonth != null) {
        final d = int.tryParse(textMonth.group(1)!);
        final mo = _monthNames[textMonth.group(2)!.toLowerCase()];
        final y = int.tryParse(textMonth.group(3)!);
        if (d != null && mo != null && y != null && d >= 1 && d <= 31) {
          base = DateTime(y, mo, d);
        }
      }
    }
    if (base == null) {
      final numeric = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$')
          .firstMatch(rawDate);
      if (numeric != null) {
        final d = int.tryParse(numeric.group(1)!);
        final mo = int.tryParse(numeric.group(2)!);
        final y = int.tryParse(numeric.group(3)!);
        if (d != null && mo != null && y != null && mo >= 1 && mo <= 12) {
          base = DateTime(y, mo, d);
        }
      }
    }
    if (base == null) return null;

    var startMins = 9 * 60 + 30;
    final slot = e.timeSlot
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final tMatch = RegExp(
      r'(\d{1,2}:\d{2}\s*(?:AM|PM)?)',
      caseSensitive: false,
    ).firstMatch(slot);
    if (tMatch != null) {
      startMins = parseTimeMinutes(tMatch.group(1)!);
    }
    return DateTime(
      base.year,
      base.month,
      base.day,
      startMins ~/ 60,
      startMins % 60,
    );
  }

  /// Returns normalized uppercase subject codes of short subjects scheduled today.
  static Set<String> todayShortSubjectCodes({
    required DateTime now,
    required List<TimetableSlot> timetableEntries,
    required List<SubjectAttendance> attendanceSubjects,
    required AppPreferences prefs,
  }) {
    final todayKey = _dayShort[now.weekday - 1];
    final todaySlots = timetableEntries.where((s) => s.dayOfWeek == todayKey);
    final shortSet = <String>{};
    for (final slot in todaySlots) {
      final att = matchAttendanceForSlot(slot, attendanceSubjects);
      if (att == null || att.delivered <= 0) continue;
      if (prefs.hiddenSubjectCodes.contains(att.subjectCode)) continue;
      final goal = effectiveGoalPercentForSubject(prefs, att.subjectCode);
      if (att.percentage < goal) {
        shortSet.add(normalizeSubjectGoalKey(att.subjectCode));
      }
    }
    return shortSet;
  }

  static (DateTime, MergedTimetableSlot)? _findNextDayFirstSlot(
    List<TimetableSlot> timetable,
    DateTime now,
  ) {
    if (timetable.isEmpty) return null;
    for (var offset = 1; offset <= 7; offset++) {
      final dt = now.add(Duration(days: offset));
      final key = _dayShort[dt.weekday - 1];
      final raw = timetable.where((s) => s.dayOfWeek == key).toList();
      if (raw.isEmpty) continue;
      final merged = mergeConsecutiveSlots(raw);
      return (dt, merged.first);
    }
    return null;
  }

  /// Returns priority-ordered context cards (index `0` is always the primary hero).
  static List<HomeHeroCardData> resolve({
    required DateTime now,
    required List<TimetableSlot> timetableEntries,
    required List<SubjectAttendance> attendanceSubjects,
    required List<ExamScheduleEntry> datesheetEntries,
    required AppPreferences prefs,
    required bool hasHostelMess,
    WeeklyMessMenu? messMenu,
  }) {
    final use24 = prefs.use24HourTime;
    final nowMins = now.hour * 60 + now.minute;
    final todayKey = _dayShort[now.weekday - 1];
    final todayRaw = timetableEntries
        .where((s) => s.dayOfWeek == todayKey)
        .toList()
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    final todayMerged = mergeConsecutiveSlots(todayRaw);
    final currentSlot = todayMerged
        .where((s) => s.startMinutes <= nowMins && s.endMinutes > nowMins)
        .firstOrNull;
    final upcomingSlot =
        todayMerged.where((s) => s.startMinutes > nowMins).firstOrNull;
    final meal = hasHostelMess
        ? resolveActiveMealWindow(now, use24Hour: use24, messMenu: messMenu)
        : null;
    final shortToday = todayShortSubjectCodes(
      now: now,
      timetableEntries: timetableEntries,
      attendanceSubjects: attendanceSubjects,
      prefs: prefs,
    );

    final cards = <HomeHeroCardData>[];

    // ------------------------------------------------------------------
    // Priority 1 — Exam Mode (today or <= 72 hours)
    // ------------------------------------------------------------------
    final upcomingExams = <(DateTime, ExamScheduleEntry)>[];
    for (final ex in datesheetEntries) {
      final start = parseExamStart(ex);
      if (start == null) continue;
      final diffMins = start.difference(now).inMinutes;
      // Include ongoing exams within 3 hours past start and upcoming within 72h
      if (diffMins >= -180 && diffMins <= 72 * 60) {
        upcomingExams.add((start, ex));
      }
    }
    upcomingExams.sort((a, b) => a.$1.compareTo(b.$1));

    if (upcomingExams.isNotEmpty) {
      final (exStart, ex) = upcomingExams.first;
      final isToday = exStart.year == now.year &&
          exStart.month == now.month &&
          exStart.day == now.day;
      final minsAway = exStart.difference(now).inMinutes;
      final timeLabel = ex.timeSlot.trim().isNotEmpty
          ? ex.timeSlot.trim()
          : formatClassTime(
              '${exStart.hour * 60 + exStart.minute}',
              use24Hour: use24,
            );
      final metaParts = [
        DateFormat('EEE, MMM d').format(exStart),
        timeLabel,
        if (ex.room.trim().isNotEmpty) formatRoomLabel(ex.room),
        if (ex.seatNo.trim().isNotEmpty) 'Seat ${ex.seatNo.trim()}',
      ];

      HomeDockedStrip? docked;
      if (hasHostelMess && meal != null && meal.isActive) {
        docked = HomeDockedStrip(
          text: '${meal.mealName} Live · ${meal.remainingLabel}',
          action: HomeDockedAction.qr,
          actionLabel: 'QR',
        );
      } else if (upcomingExams.length > 1) {
        final (nextStart, nextEx) = upcomingExams[1];
        docked = HomeDockedStrip(
          text:
              'Next · ${DateFormat('MMM d').format(nextStart)} · ${nextEx.subjectName}',
          action: HomeDockedAction.datesheet,
        );
      }

      cards.add(HomeHeroCardData(
        mode: HomeContextMode.exam,
        kicker: isToday ? 'EXAM TODAY' : 'NEXT EXAM',
        badgeLabel: isToday
            ? (minsAway <= 0 ? 'IN PROGRESS' : 'IN ${_fmtCountdown(minsAway)}')
            : 'IN ${_fmtCountdown(minsAway)}',
        accentTone: isToday ? HomeAccentTone.red : HomeAccentTone.indigo,
        title: ex.subjectName,
        subtitle: metaParts.join(' · '),
        rightBadgeLabel: ex.subjectCode.trim().isNotEmpty
            ? ex.subjectCode.trim()
            : null,
        rightBadgeTone: HomeAccentTone.indigo,
        dockedStrip: docked,
      ));
    }

    // ------------------------------------------------------------------
    // Priority 2 — Class Mode (live now OR starts within <= 60 min)
    // ------------------------------------------------------------------
    final classFocus = currentSlot ??
        ((upcomingSlot != null && (upcomingSlot.startMinutes - nowMins) <= 60)
            ? upcomingSlot
            : null);

    if (classFocus != null) {
      final isLive = currentSlot != null;
      final att = matchAttendanceForSlot(classFocus.primary, attendanceSubjects);
      final goal = att != null
          ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
          : prefs.targetAttendance;
      final afterFocus = isLive ? upcomingSlot : (() {
        final idx = todayMerged.indexOf(classFocus);
        return (idx >= 0 && idx + 1 < todayMerged.length)
            ? todayMerged[idx + 1]
            : null;
      })();

      HomeDockedStrip? docked;
      if (afterFocus != null) {
        final nextAtt =
            matchAttendanceForSlot(afterFocus.primary, attendanceSubjects);
        final nextGoal = nextAtt != null
            ? effectiveGoalPercentForSubject(prefs, nextAtt.subjectCode)
            : prefs.targetAttendance;
        final mergedTag =
            afterFocus.isMerged ? ' (${afterFocus.slotCount} slots)' : '';
        docked = HomeDockedStrip(
          text:
              'Next · ${formatClassTime(afterFocus.startTime, use24Hour: use24)} · ${afterFocus.subjectName}$mergedTag',
          attendancePercent: (nextAtt != null && nextAtt.delivered > 0)
              ? nextAtt.percentage.round()
              : null,
          attendanceTone: _toneForAttendance(nextAtt, nextGoal),
          action: HomeDockedAction.classDetail,
          slot: afterFocus,
        );
      } else if (hasHostelMess && meal != null && meal.isActive) {
        docked = HomeDockedStrip(
          text: '${meal.mealName} Live · ${meal.remainingLabel}',
          action: HomeDockedAction.qr,
          actionLabel: 'QR',
        );
      }

      final subtitleParts = [
        formatTimeRange(
          classFocus.startTime,
          classFocus.endTime,
          use24Hour: use24,
        ),
        formatRoomLabel(classFocus.room),
        if (classFocus.isMerged) '${classFocus.slotCount} slots',
      ];

      cards.add(HomeHeroCardData(
        mode: HomeContextMode.classHours,
        kicker: isLive ? 'LIVE' : 'UP NEXT',
        badgeLabel: isLive
            ? '${_fmtCountdown(classFocus.endMinutes - nowMins)} left'
            : 'IN ${_fmtCountdown(classFocus.startMinutes - nowMins)}',
        accentTone: isLive ? HomeAccentTone.red : HomeAccentTone.blue,
        title: classFocus.subjectName,
        subtitle: subtitleParts.join(' · '),
        rightBadgeLabel: _statusPillForAttendance(
          att,
          goal,
          includeAdvice: true,
        ),
        rightBadgeTone: _toneForAttendance(att, goal),
        progress: isLive
            ? ((nowMins - classFocus.startMinutes) /
                    (classFocus.endMinutes - classFocus.startMinutes)
                        .clamp(1, 300))
                .clamp(0.0, 1.0)
            : null,
        slot: classFocus,
        attendance: att,
        goalPercent: goal,
        dockedStrip: docked,
      ));
    }

    // ------------------------------------------------------------------
    // Priority 3 — Live or Upcoming Meal Mode (hosteller only, NO live class)
    // ------------------------------------------------------------------
    final showMealCard = hasHostelMess &&
        meal != null &&
        currentSlot == null &&
        (meal.isActive || meal.isUpcomingSoon);
    if (showMealCard) {
      HomeDockedStrip? docked;
      if (upcomingSlot != null) {
        final nextAtt =
            matchAttendanceForSlot(upcomingSlot.primary, attendanceSubjects);
        final nextGoal = nextAtt != null
            ? effectiveGoalPercentForSubject(prefs, nextAtt.subjectCode)
            : prefs.targetAttendance;
        docked = HomeDockedStrip(
          text:
              'Next · ${formatClassTime(upcomingSlot.startTime, use24Hour: use24)} · ${upcomingSlot.subjectName}',
          attendancePercent: (nextAtt != null && nextAtt.delivered > 0)
              ? nextAtt.percentage.round()
              : null,
          attendanceTone: _toneForAttendance(nextAtt, nextGoal),
          action: HomeDockedAction.classDetail,
          slot: upcomingSlot,
        );
      } else {
        final nextDay = _findNextDayFirstSlot(timetableEntries, now);
        if (nextDay != null) {
          final (dt, s) = nextDay;
          final nextAtt =
              matchAttendanceForSlot(s.primary, attendanceSubjects);
          final nextGoal = nextAtt != null
              ? effectiveGoalPercentForSubject(prefs, nextAtt.subjectCode)
              : prefs.targetAttendance;
          docked = HomeDockedStrip(
            text:
                'Next · ${DateFormat('EEE').format(dt)} ${formatClassTime(s.startTime, use24Hour: use24)} · ${s.subjectName}',
            attendancePercent: (nextAtt != null && nextAtt.delivered > 0)
                ? nextAtt.percentage.round()
                : null,
            attendanceTone: _toneForAttendance(nextAtt, nextGoal),
            action: HomeDockedAction.timetable,
          );
        }
      }

      if (meal.isActive) {
        cards.add(HomeHeroCardData(
          mode: HomeContextMode.meal,
          kicker: '${meal.mealName.toUpperCase()} LIVE',
          badgeLabel: meal.remainingLabel,
          accentTone: HomeAccentTone.orange,
          title: 'Hostel Mess ${meal.mealName}',
          subtitle: '${meal.windowLabel} · Ends ${meal.endTimeLabel}',
          rightBadgeLabel: 'Ends ${meal.endTimeLabel}',
          rightBadgeTone: HomeAccentTone.orange,
          progress: meal.progress,
          showOpenQrButton: true,
          dockedStrip: docked,
          mealMenuItem: resolveMealItem(messMenu, now, meal.mealName),
        ));
      } else {
        cards.add(HomeHeroCardData(
          mode: HomeContextMode.meal,
          kicker:
              '${meal.mealName.toUpperCase()} IN ${meal.minutesUntilNext}m',
          badgeLabel: meal.nextWindowRange,
          accentTone: HomeAccentTone.orange,
          title: 'Upcoming ${meal.mealName}',
          subtitle: 'Starts at ${meal.nextMealTime}',
          showOpenQrButton: true,
          dockedStrip: docked,
          mealMenuItem: resolveMealItem(messMenu, now, meal.mealName),
        ));
      }
    }

    // ------------------------------------------------------------------
    // Priority 4 — Morning Briefing / Off-Hours (only if no higher-priority card
    // or as the calm fallback when between events)
    // ------------------------------------------------------------------
    if (cards.isEmpty || (classFocus == null && !showMealCard)) {
      if (upcomingSlot != null) {
        final att =
            matchAttendanceForSlot(upcomingSlot.primary, attendanceSubjects);
        final goal = att != null
            ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
            : prefs.targetAttendance;
        final spanRange = todayRaw.isNotEmpty
            ? formatTimeRange(
                todayRaw.first.startTime,
                todayRaw.last.endTime,
                use24Hour: use24,
              )
            : '';
        final shortCount = shortToday.length;
        cards.add(HomeHeroCardData(
          mode: HomeContextMode.dayBrief,
          kicker: 'TODAY · ${todayRaw.length} CLASSES',
          badgeLabel: spanRange.isNotEmpty ? spanRange : 'SCHEDULED',
          accentTone: HomeAccentTone.blue,
          title: upcomingSlot.subjectName,
          subtitle: [
            formatClassTime(upcomingSlot.startTime, use24Hour: use24),
            formatRoomLabel(upcomingSlot.room),
            if (upcomingSlot.isMerged) '${upcomingSlot.slotCount} slots',
          ].join(' · '),
          rightBadgeLabel: _statusPillForAttendance(att, goal),
          rightBadgeTone: _toneForAttendance(att, goal),
          slot: upcomingSlot,
          attendance: att,
          goalPercent: goal,
          dockedStrip: shortCount > 0
              ? HomeDockedStrip(
                  text:
                      '$shortCount short subject${shortCount == 1 ? '' : 's'} scheduled today',
                  attendanceTone: HomeAccentTone.red,
                )
              : null,
        ));
      } else {
        final nextDay = _findNextDayFirstSlot(timetableEntries, now);
        if (nextDay != null) {
          final (dt, s) = nextDay;
          final att = matchAttendanceForSlot(s.primary, attendanceSubjects);
          final goal = att != null
              ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
              : prefs.targetAttendance;
          final isTomorrow = dt.difference(
                DateTime(now.year, now.month, now.day),
              ).inDays ==
              1;
          cards.add(HomeHeroCardData(
            mode: HomeContextMode.dayBrief,
            kicker: 'ALL DONE FOR TODAY',
            badgeLabel: isTomorrow
                ? 'TOMORROW'
                : DateFormat('EEE, MMM d').format(dt).toUpperCase(),
            accentTone: HomeAccentTone.green,
            title: s.subjectName,
            subtitle: [
              formatClassTime(s.startTime, use24Hour: use24),
              formatRoomLabel(s.room),
              if (s.isMerged) '${s.slotCount} slots',
            ].join(' · '),
            rightBadgeLabel: _statusPillForAttendance(att, goal),
            rightBadgeTone: _toneForAttendance(att, goal),
            slot: s,
            attendance: att,
            goalPercent: goal,
          ));
        } else {
          cards.add(const HomeHeroCardData(
            mode: HomeContextMode.dayBrief,
            kicker: 'ALL DONE FOR TODAY',
            badgeLabel: 'FREE DAY',
            accentTone: HomeAccentTone.green,
            title: 'No classes scheduled',
            subtitle: 'Pull down anytime to refresh from CUIMS',
          ));
        }
      }
    }

    return cards;
  }
}
