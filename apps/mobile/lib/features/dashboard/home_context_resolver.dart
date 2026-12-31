import 'package:intl/intl.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../core/services/academic_calendar_engine.dart';
import '../attendance/attendance_helpers.dart';
import '../campus/datesheet_helpers.dart';
import '../mess/mess_menu_models.dart';
import '../mess/mess_pass_helpers.dart';
import '../timetable/timetable_helpers.dart';

enum HomeContextMode { exam, classHours, meal, dayBrief }

enum HomeAccentTone { red, blue, orange, green, indigo, neutral }

enum HomeDockedAction { none, qr, classDetail, timetable, datesheet, calendar }

class HomeDockedStrip {
  const HomeDockedStrip({
    required this.text,
    this.attendancePercent,
    this.attendanceTone = HomeAccentTone.neutral,
    this.action = HomeDockedAction.none,
    this.actionLabel,
    this.slot,
    this.showLiveDot = false,
    this.liveDotTone = HomeAccentTone.red,
  });

  final String text;
  final int? attendancePercent;
  final HomeAccentTone attendanceTone;
  final HomeDockedAction action;
  final String? actionLabel;
  final MergedTimetableSlot? slot;
  final bool showLiveDot;
  final HomeAccentTone liveDotTone;
}

class HomeHeroCardData {
  const HomeHeroCardData({
    required this.cardId,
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
    this.examStageBadge,
    this.examQualifierBadge,
    this.roomStatusLabel,
    this.roomConfirmed = false,
    this.contextPill,
  });

  /// Stable semantic key (`exam`, `class`, `meal`, `dayBrief`) used to detect
  /// carousel priority flips without fighting manual user swipes.
  final String cardId;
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
  final String? examStageBadge;
  final String? examQualifierBadge;
  final String? roomStatusLabel;
  final bool roomConfirmed;
  final String? contextPill;
}

/// Pure-Dart priority resolver for the adaptive time-aware `Home` hero card stack.
///
/// Key rules:
/// - **Exam Mode** (`<= 48h` or live) stays pinned at index 0.
/// - **10-min pre-class swap:** While a class is live and the next class starts
///   in `<= 10` minutes, Next Class takes the main body and Live Class shifts
///   to the footer (`Live now · <Subject> · Xm left`) with a live dot.
/// - **Smart break & mess footer:** During a live class followed by a gap > 0m,
///   hostellers see an overlapping mess meal (with up to 3 preview dishes) if
///   one is open during the break; otherwise both hostellers and day scholars
///   see `Next · <duration> break · <start> – <end>`.
/// - **Live Mess always present:** For hostellers, whenever a mess meal is live,
///   its card is always included in the carousel:
///   - Break & next class `> 10m` away → Mess Card 1, Next Class Card 2.
///   - Break & next class `<= 10m` away → Next Class Card 1, Mess Card 2.
///   - Live class & mess live → Class Card 1, Mess Card 2.
///   - After last class & mess live → Mess Card 1, Tomorrow / All done Card 2.
class HomeContextResolver {
  const HomeContextResolver._();

  static const int preClassSwapMinutes = 10;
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

  static String _fmtBreakRange(
    int startMin,
    int endMin, {
    required bool use24Hour,
  }) {
    final samePeriod =
        !use24Hour && (startMin ~/ 60 >= 12) == (endMin ~/ 60 >= 12);
    final startStr = formatClassTime(
      '$startMin',
      use24Hour: use24Hour,
      includePeriod: !samePeriod,
    );
    final endStr = formatClassTime('$endMin', use24Hour: use24Hour);
    return '$startStr – $endStr';
  }

  static String _previewDishes(
    MealMenuItem? item,
    String stayMode, {
    int maxCount = 3,
  }) {
    if (item == null || item.isEmpty) return '';
    String raw;
    if (item.isSplit) {
      final mode = stayMode.trim().toLowerCase();
      raw = mode == 'girls'
          ? item.girls!.trim()
          : (mode == 'boys' ? item.boys!.trim() : item.singleLineSummary);
    } else {
      raw = item.singleLineSummary;
    }
    final parts = raw
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .take(maxCount)
        .toList();
    return parts.join(', ');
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

  /// Parses CUIMS exam date strings (`"10 Dec 2026"`, `"08 Dec\n2026"`,
  /// `"28 November 2026"`, `dd-MM-yyyy`, `dd/MM/yyyy`, ISO `yyyy-MM-dd`)
  /// stripping `\r`, `\n`, `\t`, and `\u00A0`, then combines with `timeSlot`.
  static DateTime? parseExamStart(ExamScheduleEntry e) =>
      parseExamStartDateTime(e);

  static String _formatExamTime24Hour(
    String rawSlot, {
    required DateTime fallback,
  }) {
    final clean = rawSlot
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty || clean == '-') {
      return formatClassTime(
        '${fallback.hour * 60 + fallback.minute}',
        use24Hour: true,
      );
    }
    final parts = clean
        .split(RegExp(r'\s*[-–—]\s*|\s+to\s+', caseSensitive: false))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length >= 2) {
      final s = formatClassTime(parts[0], use24Hour: true);
      final e = formatClassTime(parts[1], use24Hour: true);
      return '$s – $e';
    }
    return formatClassTime(clean, use24Hour: true);
  }

  static String _fmtExamCountdown(int minsAway) {
    if (minsAway <= 0) return 'EXAM LIVE';
    if (minsAway < 60) return 'IN ${minsAway}M';
    if (minsAway < 24 * 60) {
      final h = minsAway ~/ 60;
      final m = minsAway % 60;
      return m > 0 ? 'IN ${h}H ${m}M' : 'IN ${h}H';
    }
    final days = (minsAway / 1440).round().clamp(1, 30);
    return days == 1 ? 'IN 1 DAY' : 'IN $days DAYS';
  }

  /// Returns normalized uppercase subject codes of short subjects scheduled today.
  static Set<String> todayShortSubjectCodes({
    required DateTime now,
    required List<TimetableSlot> timetableEntries,
    required List<SubjectAttendance> attendanceSubjects,
    required AppPreferences prefs,
    AcademicCalendar? academicCalendar,
  }) {
    final engine = AcademicCalendarEngine(academicCalendar);
    final effectiveWd = engine.effectiveTimetableWeekday(now);
    if (effectiveWd == null) return const {};
    final todayKey = _dayShort[effectiveWd - 1];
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
    DateTime now, {
    AcademicCalendarEngine? calendarEngine,
  }) {
    if (timetable.isEmpty) return null;
    for (var offset = 1; offset <= 14; offset++) {
      final dt = now.add(Duration(days: offset));
      final effectiveWd = calendarEngine != null
          ? calendarEngine.effectiveTimetableWeekday(dt)
          : dt.weekday;
      if (effectiveWd == null) continue;
      final key = _dayShort[effectiveWd - 1];
      final raw = timetable.where((s) => s.dayOfWeek == key).toList();
      if (raw.isEmpty) continue;
      final merged = mergeConsecutiveSlots(raw);
      return (dt, merged.first);
    }
    return null;
  }

  static String _classSubtitle(
    MergedTimetableSlot slot, {
    required bool use24Hour,
    bool includeRange = true,
  }) {
    final parts = [
      includeRange
          ? formatTimeRange(slot.startTime, slot.endTime, use24Hour: use24Hour)
          : formatClassTime(slot.startTime, use24Hour: use24Hour),
      formatRoomLabel(slot.room),
      if (slot.isMerged) '${slot.slotCount} slots',
    ];
    return parts.join(' · ');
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
    AcademicCalendar? academicCalendar,
    List<String> importantMessages = const [],
  }) {
    final use24 = prefs.use24HourTime;
    final effectiveMess = hasHostelMess && !prefs.isDayScholar;
    final nowMins = now.hour * 60 + now.minute;
    final calendarEngine = AcademicCalendarEngine(academicCalendar);
    final todayHoliday = calendarEngine.holidayOn(now);
    final todayWorkingSat = calendarEngine.workingSaturdayFor(now);
    final effectiveWd = calendarEngine.effectiveTimetableWeekday(now);
    final workingSatPill = (todayHoliday == null &&
            todayWorkingSat != null &&
            todayWorkingSat.followsWeekdayName != null)
        ? 'Working Saturday · Follows ${todayWorkingSat.followsWeekdayName}'
        : null;
    final todayKey = effectiveWd != null
        ? _dayShort[effectiveWd - 1]
        : _dayShort[now.weekday - 1];
    final todayRaw = todayHoliday != null
        ? <TimetableSlot>[]
        : (timetableEntries.where((s) => s.dayOfWeek == todayKey).toList()
          ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes)));
    final todayMerged = mergeConsecutiveSlots(todayRaw);
    final currentSlot = todayMerged
        .where((s) => s.startMinutes <= nowMins && s.endMinutes > nowMins)
        .firstOrNull;
    final upcomingSlot =
        todayMerged.where((s) => s.startMinutes > nowMins).firstOrNull;
    final meal = effectiveMess
        ? resolveActiveMealWindow(now, use24Hour: use24, messMenu: messMenu)
        : null;
    final messIsLive = effectiveMess && meal != null && meal.isActive;
    final messIsUpcomingSoon =
        effectiveMess && meal != null && !meal.isActive && meal.isUpcomingSoon;
    final shortToday = todayShortSubjectCodes(
      now: now,
      timetableEntries: timetableEntries,
      attendanceSubjects: attendanceSubjects,
      prefs: prefs,
      academicCalendar: academicCalendar,
    );

    final cards = <HomeHeroCardData>[];

    // ------------------------------------------------------------------
    // Priority 1 — Exam Mode (live or <= 48 hours / 2 days before exam)
    // ------------------------------------------------------------------
    final upcomingExams = <(DateTime, ExamScheduleEntry)>[];
    for (final ex in datesheetEntries) {
      final start = parseExamStart(ex);
      if (start == null) continue;
      final diffMins = start.difference(now).inMinutes;
      if (diffMins >= -180 && diffMins <= 48 * 60) {
        upcomingExams.add((start, ex));
      }
    }
    upcomingExams.sort((a, b) => a.$1.compareTo(b.$1));

    if (upcomingExams.isNotEmpty) {
      final roomMatches = matchExamRooms(datesheetEntries, importantMessages);
      final (exStart, ex) = upcomingExams.first;
      final isToday = exStart.year == now.year &&
          exStart.month == now.month &&
          exStart.day == now.day;
      final minsAway = exStart.difference(now).inMinutes;
      final matched = roomMatches[examMatchKey(ex)];
      final roomConfirmed = matched != null && matched.roomChipLabel.isNotEmpty;
      final roomLabel = examRoomDisplayLabel(matched, isCompleted: false);
      final stageBadge = parseExamStageBadge(ex.category);
      final blockLabel = (matched != null && matched.block.isNotEmpty)
          ? matched.block
          : formatExamBlock(ex.room);
      final slotLabel = examSlotLabel(ex.seatNo);
      final timeLabel = use24
          ? _formatExamTime24Hour(ex.timeSlot, fallback: exStart)
          : formatExamTime12Hour(ex.timeSlot);
      final examTitle = formatExamTitleCase(ex.subjectName);
      final metaParts = [
        DateFormat('EEE, MMM d').format(exStart),
        timeLabel,
        if (blockLabel.isNotEmpty) blockLabel,
        if (slotLabel.isNotEmpty) slotLabel,
      ];

      HomeDockedStrip? docked;
      if (messIsLive) {
        docked = HomeDockedStrip(
          text: '${meal.mealName} Live · ${meal.remainingLabel}',
          action: HomeDockedAction.qr,
          actionLabel: 'QR',
        );
      } else if (upcomingExams.length > 1) {
        final (nextStart, nextEx) = upcomingExams[1];
        docked = HomeDockedStrip(
          text:
              'Next · ${DateFormat('MMM d').format(nextStart)} · ${formatExamTitleCase(nextEx.subjectName)}',
          action: HomeDockedAction.datesheet,
        );
      }

      cards.add(HomeHeroCardData(
        cardId: 'exam',
        mode: HomeContextMode.exam,
        kicker: isToday ? 'EXAM TODAY' : 'NEXT EXAM',
        badgeLabel: _fmtExamCountdown(minsAway),
        accentTone: isToday ? HomeAccentTone.red : HomeAccentTone.indigo,
        title: examTitle,
        subtitle: metaParts.join(' · '),
        rightBadgeLabel: ex.subjectCode.trim().isNotEmpty
            ? ex.subjectCode.trim()
            : null,
        rightBadgeTone: HomeAccentTone.indigo,
        dockedStrip: docked,
        examStageBadge: stageBadge.stage.isNotEmpty ? stageBadge.stage : null,
        examQualifierBadge:
            stageBadge.qualifier.isNotEmpty ? stageBadge.qualifier : null,
        roomStatusLabel: roomLabel.isNotEmpty ? roomLabel : null,
        roomConfirmed: roomConfirmed,
      ));
    }

    // ------------------------------------------------------------------
    // Build Candidate Class Card (live, swapped <= 10m pre-class, or upcoming)
    // ------------------------------------------------------------------
    final shouldSwapPreClass = currentSlot != null &&
        upcomingSlot != null &&
        (upcomingSlot.startMinutes - nowMins) <= preClassSwapMinutes;

    HomeHeroCardData? classCard;
    if (shouldSwapPreClass) {
      final minsToNext = upcomingSlot.startMinutes - nowMins;
      final minsLeftCurrent = currentSlot.endMinutes - nowMins;
      final nextAtt =
          matchAttendanceForSlot(upcomingSlot.primary, attendanceSubjects);
      final nextGoal = nextAtt != null
          ? effectiveGoalPercentForSubject(prefs, nextAtt.subjectCode)
          : prefs.targetAttendance;
      classCard = HomeHeroCardData(
        cardId: 'class',
        mode: HomeContextMode.classHours,
        kicker: 'UP NEXT',
        badgeLabel: 'IN ${_fmtCountdown(minsToNext)}',
        accentTone: HomeAccentTone.blue,
        title: upcomingSlot.subjectName,
        subtitle: _classSubtitle(upcomingSlot, use24Hour: use24),
        rightBadgeLabel: _statusPillForAttendance(
          nextAtt,
          nextGoal,
          includeAdvice: true,
        ),
        rightBadgeTone: _toneForAttendance(nextAtt, nextGoal),
        slot: upcomingSlot,
        attendance: nextAtt,
        goalPercent: nextGoal,
        contextPill: workingSatPill,
        dockedStrip: HomeDockedStrip(
          text:
              'Live now · ${currentSlot.subjectName} · ${_fmtCountdown(minsLeftCurrent)} left',
          action: HomeDockedAction.classDetail,
          slot: currentSlot,
          showLiveDot: true,
          liveDotTone: HomeAccentTone.red,
        ),
      );
    } else if (currentSlot != null) {
      final att = matchAttendanceForSlot(currentSlot.primary, attendanceSubjects);
      final goal = att != null
          ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
          : prefs.targetAttendance;

      HomeDockedStrip? docked;
      if (upcomingSlot != null) {
        final gapMins = upcomingSlot.startMinutes - currentSlot.endMinutes;
        if (gapMins > 0) {
          final overlappingMeal = effectiveMess
              ? findOverlappingMealWindow(
                  now,
                  startMin: currentSlot.endMinutes,
                  endMin: upcomingSlot.startMinutes,
                  messMenu: messMenu,
                )
              : null;
          if (overlappingMeal != null) {
            final endsLabel = formatClassTime(
              '${overlappingMeal.endMin}',
              use24Hour: use24,
            );
            final dishesPreview = _previewDishes(
              resolveMealItem(messMenu, now, overlappingMeal.name),
              prefs.stayMode,
            );
            docked = HomeDockedStrip(
              text: dishesPreview.isNotEmpty
                  ? 'Next · ${overlappingMeal.name} (Ends $endsLabel) · $dishesPreview'
                  : 'Next · ${overlappingMeal.name} (Ends $endsLabel)',
              action: HomeDockedAction.qr,
              actionLabel: 'QR',
            );
          } else {
            final breakRange = _fmtBreakRange(
              currentSlot.endMinutes,
              upcomingSlot.startMinutes,
              use24Hour: use24,
            );
            docked = HomeDockedStrip(
              text: 'Next · ${_fmtCountdown(gapMins)} break · $breakRange',
              action: HomeDockedAction.classDetail,
              slot: upcomingSlot,
            );
          }
        } else {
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
        }
      } else if (messIsLive) {
        docked = HomeDockedStrip(
          text: '${meal.mealName} Live · ${meal.remainingLabel}',
          action: HomeDockedAction.qr,
          actionLabel: 'QR',
        );
      }

      classCard = HomeHeroCardData(
        cardId: 'class',
        mode: HomeContextMode.classHours,
        kicker: 'LIVE',
        badgeLabel: '${_fmtCountdown(currentSlot.endMinutes - nowMins)} left',
        accentTone: HomeAccentTone.red,
        title: currentSlot.subjectName,
        subtitle: _classSubtitle(currentSlot, use24Hour: use24),
        rightBadgeLabel: _statusPillForAttendance(
          att,
          goal,
          includeAdvice: true,
        ),
        rightBadgeTone: _toneForAttendance(att, goal),
        progress: ((nowMins - currentSlot.startMinutes) /
                (currentSlot.endMinutes - currentSlot.startMinutes)
                    .clamp(1, 300))
            .clamp(0.0, 1.0),
        slot: currentSlot,
        attendance: att,
        goalPercent: goal,
        contextPill: workingSatPill,
        dockedStrip: docked,
      );
    } else if (upcomingSlot != null &&
        ((upcomingSlot.startMinutes - nowMins) <= 60 || messIsLive)) {
      final minsAway = upcomingSlot.startMinutes - nowMins;
      final att =
          matchAttendanceForSlot(upcomingSlot.primary, attendanceSubjects);
      final goal = att != null
          ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
          : prefs.targetAttendance;
      final idx = todayMerged.indexOf(upcomingSlot);
      final afterUpcoming = (idx >= 0 && idx + 1 < todayMerged.length)
          ? todayMerged[idx + 1]
          : null;

      HomeDockedStrip? docked;
      if (afterUpcoming != null) {
        final nextAtt =
            matchAttendanceForSlot(afterUpcoming.primary, attendanceSubjects);
        final nextGoal = nextAtt != null
            ? effectiveGoalPercentForSubject(prefs, nextAtt.subjectCode)
            : prefs.targetAttendance;
        docked = HomeDockedStrip(
          text:
              'Next · ${formatClassTime(afterUpcoming.startTime, use24Hour: use24)} · ${afterUpcoming.subjectName}',
          attendancePercent: (nextAtt != null && nextAtt.delivered > 0)
              ? nextAtt.percentage.round()
              : null,
          attendanceTone: _toneForAttendance(nextAtt, nextGoal),
          action: HomeDockedAction.classDetail,
          slot: afterUpcoming,
        );
      } else if (messIsLive) {
        docked = HomeDockedStrip(
          text: '${meal.mealName} Live · ${meal.remainingLabel}',
          action: HomeDockedAction.qr,
          actionLabel: 'QR',
        );
      }

      classCard = HomeHeroCardData(
        cardId: 'class',
        mode: HomeContextMode.classHours,
        kicker: 'UP NEXT',
        badgeLabel: 'IN ${_fmtCountdown(minsAway)}',
        accentTone: HomeAccentTone.blue,
        title: upcomingSlot.subjectName,
        subtitle: _classSubtitle(upcomingSlot, use24Hour: use24),
        rightBadgeLabel: _statusPillForAttendance(
          att,
          goal,
          includeAdvice: true,
        ),
        rightBadgeTone: _toneForAttendance(att, goal),
        slot: upcomingSlot,
        attendance: att,
        goalPercent: goal,
        contextPill: workingSatPill,
        dockedStrip: docked,
      );
    }

    // ------------------------------------------------------------------
    // Build Candidate Mess Card (always present when mess is LIVE!)
    // ------------------------------------------------------------------
    HomeHeroCardData? mealCard;
    if (messIsLive || (currentSlot == null && messIsUpcomingSoon)) {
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
        final nextDay = _findNextDayFirstSlot(
          timetableEntries,
          now,
          calendarEngine: calendarEngine,
        );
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
        mealCard = HomeHeroCardData(
          cardId: 'meal',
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
        );
      } else {
        mealCard = HomeHeroCardData(
          cardId: 'meal',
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
        );
      }
    }

    // ------------------------------------------------------------------
    // Build Candidate Morning Briefing / Tomorrow / All Done Card
    // ------------------------------------------------------------------
    HomeHeroCardData? dayBriefCard;
    if (todayHoliday != null) {
      final isLongWknd = calendarEngine.isLongWeekendFor(todayHoliday);
      final nextDay = _findNextDayFirstSlot(
        timetableEntries,
        now,
        calendarEngine: calendarEngine,
      );
      HomeDockedStrip? docked;
      if (messIsLive) {
        docked = HomeDockedStrip(
          text: '${meal.mealName} Live · ${meal.remainingLabel}',
          action: HomeDockedAction.qr,
          actionLabel: 'QR',
        );
      } else if (nextDay != null) {
        final (dt, s) = nextDay;
        docked = HomeDockedStrip(
          text:
              'Next · ${DateFormat('EEE, MMM d').format(dt)} ${formatClassTime(s.startTime, use24Hour: use24)} · ${s.subjectName}',
          action: HomeDockedAction.calendar,
        );
      }
      dayBriefCard = HomeHeroCardData(
        cardId: 'holiday',
        mode: HomeContextMode.dayBrief,
        kicker: 'CAMPUS HOLIDAY',
        badgeLabel: isLongWknd ? 'LONG WEEKEND' : 'HOLIDAY',
        accentTone: HomeAccentTone.green,
        title: 'Campus Holiday · ${todayHoliday.title}',
        subtitle: 'No regular classes scheduled today',
        dockedStrip: docked,
      );
    } else {
      final needsDayBrief = (currentSlot == null && classCard == null) &&
          (cards.isEmpty && mealCard == null || (messIsLive && upcomingSlot == null));
      if (needsDayBrief) {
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
          dayBriefCard = HomeHeroCardData(
            cardId: 'dayBrief',
            mode: HomeContextMode.dayBrief,
            kicker: 'TODAY · ${todayRaw.length} CLASSES',
            badgeLabel: spanRange.isNotEmpty ? spanRange : 'SCHEDULED',
            accentTone: HomeAccentTone.blue,
            title: upcomingSlot.subjectName,
            subtitle: _classSubtitle(
              upcomingSlot,
              use24Hour: use24,
              includeRange: false,
            ),
            rightBadgeLabel: _statusPillForAttendance(att, goal),
            rightBadgeTone: _toneForAttendance(att, goal),
            slot: upcomingSlot,
            attendance: att,
            goalPercent: goal,
            contextPill: workingSatPill,
            dockedStrip: shortCount > 0
                ? HomeDockedStrip(
                    text:
                        '$shortCount short subject${shortCount == 1 ? '' : 's'} scheduled today',
                    attendanceTone: HomeAccentTone.red,
                  )
                : null,
          );
        } else {
          final nextDay = _findNextDayFirstSlot(
            timetableEntries,
            now,
            calendarEngine: calendarEngine,
          );
          if (nextDay != null) {
            final (dt, s) = nextDay;
            final att = matchAttendanceForSlot(s.primary, attendanceSubjects);
            final goal = att != null
                ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
                : prefs.targetAttendance;
            final isTomorrow = dt
                    .difference(DateTime(now.year, now.month, now.day))
                    .inDays ==
                1;
            dayBriefCard = HomeHeroCardData(
              cardId: 'dayBrief',
              mode: HomeContextMode.dayBrief,
              kicker: 'ALL DONE FOR TODAY',
              badgeLabel: isTomorrow
                  ? 'TOMORROW'
                  : DateFormat('EEE, MMM d').format(dt).toUpperCase(),
              accentTone: HomeAccentTone.green,
              title: s.subjectName,
              subtitle: _classSubtitle(
                s,
                use24Hour: use24,
                includeRange: false,
              ),
              rightBadgeLabel: _statusPillForAttendance(att, goal),
              rightBadgeTone: _toneForAttendance(att, goal),
              slot: s,
              attendance: att,
              goalPercent: goal,
            );
          } else {
            dayBriefCard = const HomeHeroCardData(
              cardId: 'dayBrief',
              mode: HomeContextMode.dayBrief,
              kicker: 'ALL DONE FOR TODAY',
              badgeLabel: 'FREE DAY',
              accentTone: HomeAccentTone.green,
              title: 'No classes scheduled',
              subtitle: 'Pull down anytime to refresh from CUIMS',
            );
          }
        }
      }
    }

    // ------------------------------------------------------------------
    // Carousel Ordering Rules (Task 3A)
    // ------------------------------------------------------------------
    if (todayHoliday != null) {
      // On a campus holiday, keep holiday hero card primary (after any exam card).
      if (dayBriefCard != null) cards.add(dayBriefCard);
      if (mealCard != null) cards.add(mealCard);
    } else if (currentSlot != null) {
      // Live class active (or swapped into Next Class <= 10m):
      // Class Card 1, Live Mess Card 2.
      if (classCard != null) cards.add(classCard);
      if (mealCard != null) cards.add(mealCard);
    } else if (upcomingSlot != null) {
      final imminentClass =
          (upcomingSlot.startMinutes - nowMins) <= preClassSwapMinutes;
      if (imminentClass) {
        // Break & next class <= 10m away: Next Class promotes to Card 1!
        if (classCard != null) cards.add(classCard);
        if (mealCard != null) cards.add(mealCard);
      } else {
        // Break & next class > 10m away: Live/Upcoming Mess Card 1, Class Card 2.
        if (mealCard != null) cards.add(mealCard);
        if (classCard != null) cards.add(classCard);
      }
    } else {
      // After last class of the day: Live/Upcoming Mess Card 1, Tomorrow Card 2.
      if (mealCard != null) cards.add(mealCard);
      if (dayBriefCard != null) cards.add(dayBriefCard);
    }

    if (cards.isEmpty && dayBriefCard != null) {
      cards.add(dayBriefCard);
    }

    return cards;
  }
}
