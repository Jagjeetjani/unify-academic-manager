import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../shell/main_shell.dart';
import 'class_detail_sheet.dart';
import 'timetable_helpers.dart';

class TimetablePage extends ConsumerStatefulWidget {
  const TimetablePage({super.key});

  @override
  ConsumerState<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends ConsumerState<TimetablePage> {
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const _allWeekDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  late String _selectedDay;
  int _dayDirection = 1;
  bool _weekMode = false;

  @override
  void initState() {
    super.initState();
    final wd = DateTime.now().weekday;
    _selectedDay = wd >= 1 && wd <= 6 ? _days[wd - 1] : 'Mon';
  }

  String _daySummaryLine(
    String day,
    List<TimetableSlot> rawSlots, {
    required bool use24Hour,
  }) {
    final dayUpper = day.toUpperCase();
    if (rawSlots.isEmpty) return '$dayUpper · No classes scheduled';
    final count = rawSlots.length;
    final word = count == 1 ? 'CLASS' : 'CLASSES';
    final first = rawSlots.first;
    final last = rawSlots.reduce(
      (a, b) => a.endMinutes >= b.endMinutes ? a : b,
    );
    final range = formatTimeRange(
      first.startTime,
      last.endTime,
      use24Hour: use24Hour,
    );
    return '$dayUpper · $count $word · $range';
  }

  void _saveNote(String key, String text) {
    final prefs = ref.read(appControllerProvider).preferences;
    final nextNotes = Map<String, String>.from(prefs.classNotes);
    if (text.isEmpty) {
      nextNotes.remove(key);
    } else {
      nextNotes[key] = text;
    }
    ref.read(appControllerProvider.notifier).updatePreferences(
          prefs.copyWith(classNotes: nextNotes),
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(
        icon: Icons.calendar_view_day_outlined,
        title: 'No timetable loaded',
        subtitle: 'Sync with CUIMS to view your weekly schedule.',
      );
    }

    final prefs = state.preferences;
    final use24Hour = prefs.use24HourTime;
    final now = DateTime.now();
    final todayName = now.weekday >= 1 && now.weekday <= 7
        ? _allWeekDays[now.weekday - 1]
        : 'Mon';
    final isViewingToday = _selectedDay == todayName;

    final dayRawSlots = snap.timetable
        .where((s) => s.dayOfWeek == _selectedDay)
        .toList()
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    // Keep every CUIMS period separate (1:1 card per slot matching header class count).
    final daySlots = [
      for (final s in dayRawSlots)
        MergedTimetableSlot(
          entries: [s],
          startMinutes: s.startMinutes,
          endMinutes: s.endMinutes,
          startTime: s.startTime,
          endTime: s.endTime,
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Timetable'),
        actions: [
          CuAnimatedRefreshButton(
            tooltip: 'Refresh timetable',
            size: 20,
            isLoading: state.isSectionBusy('timetable'),
            completedSeq: state.completedSeqFor('timetable'),
            onPressed: () =>
                ref.read(appControllerProvider.notifier).refreshTimetable(),
          ),
          IconButton(
            tooltip: _weekMode ? 'Day view' : 'Week overview',
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _weekMode = !_weekMode);
            },
            icon: Icon(
              _weekMode
                  ? Icons.view_day_outlined
                  : Icons.calendar_view_week_rounded,
            ),
          ),
          IconButton(
            tooltip: 'Export .ics calendar',
            onPressed: () async {
              final ics = IcsExporter.exportTimetable(snap.timetable);
              await Share.share(ics, subject: 'Unify Timetable (.ics)');
            },
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_weekMode) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _daySummaryLine(
                  _selectedDay,
                  dayRawSlots,
                  use24Hour: use24Hour,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: CuType.kicker.copyWith(
                  fontSize: 11.5,
                  letterSpacing: 0.35,
                  color: CuPalette.secondaryLabel(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: CuPalette.secondaryFill(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Stack(
                  children: [
                    AnimatedAlign(
                      alignment: Alignment(
                        -1.0 +
                            (2.0 *
                                _days.indexOf(_selectedDay).clamp(0, _days.length - 1) /
                                (_days.length - 1)),
                        0,
                      ),
                      duration: isReducedMotion(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      child: FractionallySizedBox(
                        widthFactor: 1 / _days.length,
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: CuPalette.blue(context),
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var i = 0; i < _days.length; i++)
                          Expanded(
                            child: _DayPill(
                              day: _days[i],
                              count: snap.timetable
                                  .where((s) => s.dayOfWeek == _days[i])
                                  .length,
                              selected: _days[i] == _selectedDay,
                              isToday: _days[i] == todayName,
                              onTap: () {
                                if (_selectedDay != _days[i]) {
                                  final prevIdx = _days.indexOf(_selectedDay);
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _dayDirection = i >= prevIdx ? 1 : -1;
                                    _selectedDay = _days[i];
                                  });
                                }
                              },
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          Expanded(
            child: _weekMode
                ? _buildWeekOverview(snap.timetable, use24Hour: use24Hour)
                : CuDirectionalSwitch(
                    direction: _dayDirection,
                    duration: const Duration(milliseconds: 200),
                    child: KeyedSubtree(
                      key: ValueKey('tt-day-$_selectedDay'),
                      child: _buildDaySchedule(
                        daySlots,
                        attendance: snap.attendance,
                        targetPercent: prefs.targetAttendance,
                        subjectGoals: prefs.subjectGoals,
                        classNotes: prefs.classNotes,
                        use24Hour: use24Hour,
                        isViewingToday: isViewingToday,
                        nowMinutes: now.hour * 60 + now.minute,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDaySchedule(
    List<MergedTimetableSlot> slots, {
    required List<SubjectAttendance> attendance,
    required double targetPercent,
    required Map<String, int> subjectGoals,
    required Map<String, String> classNotes,
    required bool use24Hour,
    required bool isViewingToday,
    required int nowMinutes,
  }) {
    if (slots.isEmpty) {
      return EmptyHint(
        icon: Icons.weekend_outlined,
        title: 'No classes on $_selectedDay',
        subtitle: 'Free day',
      );
    }

    final nextIdx = isViewingToday
        ? slots.indexWhere((s) => s.startMinutes > nowMinutes)
        : -1;
    final bottomPad =
        kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
      itemCount: slots.length,
      itemBuilder: (ctx, i) {
        final slot = slots[i];
        final prev = i > 0 ? slots[i - 1] : null;
        final gapMins = prev != null ? slot.startMinutes - prev.endMinutes : 0;
        final prevBlock = prev != null ? extractBlockCode(prev.room) : null;
        final nextBlock = extractBlockCode(slot.room);
        final blockChanged =
            prevBlock != null && nextBlock != null && prevBlock != nextBlock;
        final showGapDivider =
            prev != null && (gapMins >= 15 || blockChanged);

        final isDark = CuPalette.isDark(context);
        final baseColor =
            CuPalette.sessionTypeColor(slot.sessionType, dark: isDark);
        final isPast = isViewingToday && nowMinutes > slot.endMinutes;
        final isOngoing = isViewingToday &&
            nowMinutes >= slot.startMinutes &&
            nowMinutes <= slot.endMinutes;
        final isNext = isViewingToday && i == nextIdx;
        final minsLeft = isOngoing ? (slot.endMinutes - nowMinutes) : 0;
        final elapsedProgress = isOngoing &&
                slot.endMinutes > slot.startMinutes
            ? ((nowMinutes - slot.startMinutes) /
                    (slot.endMinutes - slot.startMinutes))
                .clamp(0.0, 1.0)
            : 0.0;

        final att = matchAttendanceForSlot(slot.primary, attendance);
        final slotTarget = att != null
            ? (subjectGoals[normalizeSubjectGoalKey(att.subjectCode)]
                    ?.clamp(60, 95)
                    .toDouble() ??
                targetPercent)
            : targetPercent;
        final noteText = classNotes[slot.noteKey] ?? '';
        final room = formatRoomLabel(slot.room);
        final group = formatGroupLabel(slot.group);
        final metaParts = [
          room,
          if (slot.teacherName.trim().isNotEmpty) slot.teacherName.trim(),
          if (group.isNotEmpty) group,
        ].join(' · ');

        final card = CuPressable(
          onTap: () => showClassDetailSheet(
            ctx,
            slot: slot,
            attendance: att,
            targetPercent: slotTarget,
            use24Hour: use24Hour,
            initialNote: noteText,
            onSaveNote: (text) => _saveNote(slot.noteKey, text),
          ),
          child: CuGroupedCard(
            padding: const EdgeInsets.all(14),
            borderColor: isOngoing
                ? baseColor.withValues(alpha: isDark ? 0.65 : 0.45)
                : null,
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _TimeColumn(
                    startTime: slot.startTime,
                    endTime: slot.endTime,
                    use24Hour: use24Hour,
                  ),
                  Container(
                    width: 3,
                    height: 52,
                    margin: const EdgeInsets.symmetric(horizontal: 11),
                    decoration: BoxDecoration(
                      color: isPast
                          ? CuPalette.tertiaryLabel(context)
                          : baseColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  SubjectTypeChip(type: slot.sessionType),
                                  if (slot.subjectCode.trim().isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        slot.subjectCode.trim(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: CuPalette.secondaryLabel(
                                              context),
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (slot.isMerged) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            CuPalette.secondaryFill(context),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '${slot.slotCount} slots',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: CuPalette.secondaryLabel(
                                              context),
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (att != null) ...[
                              const SizedBox(width: 6),
                              _AttendanceCornerPill(
                                attendance: att,
                                targetPercent: slotTarget,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          slot.subjectName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: CuType.rowTitle.copyWith(
                            color: CuPalette.label(context),
                            height: 1.22,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          metaParts,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                        if (isOngoing || isNext || noteText.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              if (isOngoing)
                                _LiveStatusPill(minutesLeft: minsLeft),
                              if (isNext)
                                StatusPill(
                                  label:
                                      'In ${formatDurationCompact(slot.startMinutes - nowMinutes)}',
                                  color: CuPalette.blue(context),
                                ),
                              if (noteText.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: CuPalette.secondaryFill(context)
                                        .withValues(alpha: isDark ? 0.8 : 0.65),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.sticky_note_2_outlined,
                                        size: 11.5,
                                        color:
                                            CuPalette.secondaryLabel(context),
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          noteText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: CuPalette.label(context),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (isOngoing) ...[
                const SizedBox(height: 10),
                CuSlimProgressBar(
                  progress: elapsedProgress,
                  color: baseColor,
                  height: 4,
                ),
              ],
            ],
          ),
        ),
        );

        return Column(
          children: [
            if (showGapDivider)
              _GapDivider(
                gapMins: gapMins,
                prevBlock: blockChanged ? prevBlock : null,
                nextBlock: blockChanged ? nextBlock : null,
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: isPast ? Opacity(opacity: 0.58, child: card) : card,
            ),
          ],
        );
      },
    );
  }

  Widget _buildWeekOverview(
    List<TimetableSlot> all, {
    required bool use24Hour,
  }) {
    final bottomPad =
        kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;
    final hasSun = all.any((s) => s.dayOfWeek == 'Sun');
    final days = hasSun ? _allWeekDays : _days;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
      children: days.map((d) {
        final rawSlots = all.where((s) => s.dayOfWeek == d).toList()
          ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: CuGroupedCard(
            padding: const EdgeInsets.all(14),
            onTap: d == 'Sun'
                ? null
                : () => setState(() {
                      _selectedDay = d;
                      _weekMode = false;
                    }),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      d,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
                    StatusPill(
                      label: rawSlots.isEmpty
                          ? 'Free'
                          : '${rawSlots.length} class${rawSlots.length == 1 ? '' : 'es'}',
                      color: rawSlots.isEmpty
                          ? CuPalette.green(context)
                          : CuPalette.blue(context),
                    ),
                  ],
                ),
                if (rawSlots.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: rawSlots
                        .map((s) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: CuPalette.sessionTypeColor(
                                  s.sessionType,
                                  dark: CuPalette.isDark(context),
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${formatClassTime(s.startTime, use24Hour: use24Hour)} '
                                '${s.subjectName.split(" ").first} (${formatRoomLabel(s.room)})',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ))
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _AttendanceCornerPill extends StatelessWidget {
  const _AttendanceCornerPill({
    required this.attendance,
    required this.targetPercent,
  });

  final SubjectAttendance attendance;
  final double targetPercent;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    if (attendance.delivered <= 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: CuPalette.secondaryFill(context),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '—',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: CuPalette.secondaryLabel(context),
          ),
        ),
      );
    }

    final pct = attendance.percentage;
    final safeSkip = AttendancePredictor.safeToSkip(
      effectiveAttended: attendance.effectiveAttended,
      delivered: attendance.delivered,
      targetPercent: targetPercent,
    );
    final Color color;
    if (pct < targetPercent) {
      color = CuPalette.red(context);
    } else if (safeSkip == 0) {
      color = CuPalette.orange(context);
    } else {
      color = CuPalette.green(context);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.2 : 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '${pct.round()}%',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _LiveStatusPill extends StatelessWidget {
  const _LiveStatusPill({required this.minutesLeft});
  final int minutesLeft;

  @override
  Widget build(BuildContext context) {
    final red = CuPalette.red(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: red.withValues(alpha: CuPalette.isDark(context) ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CuPulsingDot(color: red, size: 5.5),
          const SizedBox(width: 3),
          Text(
            'LIVE · ${minutesLeft}m left',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: red,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _GapDivider extends StatelessWidget {
  const _GapDivider({
    required this.gapMins,
    required this.prevBlock,
    required this.nextBlock,
  });

  final int gapMins;
  final String? prevBlock;
  final String? nextBlock;

  @override
  Widget build(BuildContext context) {
    final blockChanged = prevBlock != null && nextBlock != null;
    final parts = <String>[
      if (gapMins >= 15) '${formatDurationCompact(gapMins)} break',
      if (blockChanged) 'Move: $prevBlock → $nextBlock',
    ];
    final label = parts.join(' · ');
    final secondary = CuPalette.secondaryLabel(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxLabelW = (constraints.maxWidth - 60).clamp(60.0, double.infinity);
          return Row(
            children: [
              Expanded(
                child: Divider(height: 0.6, color: CuPalette.separator(context)),
              ),
              const SizedBox(width: 8),
              Icon(
                blockChanged
                    ? Icons.directions_walk_rounded
                    : Icons.schedule_rounded,
                size: 12.5,
                color: secondary,
              ),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxLabelW),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: secondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Divider(height: 0.6, color: CuPalette.separator(context)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DayPill extends StatelessWidget {
  const _DayPill({
    required this.day,
    required this.count,
    required this.selected,
    required this.isToday,
    required this.onTap,
  });

  final String day;
  final int count;
  final bool selected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final blue = CuPalette.blue(context);
    final fg = selected ? Colors.white : CuPalette.label(context);
    final subFg = selected
        ? Colors.white.withValues(alpha: 0.85)
        : CuPalette.secondaryLabel(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedDefaultTextStyle(
              duration: isReducedMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: fg,
              ),
              child: Text(day, maxLines: 1, softWrap: false),
            ),
            const SizedBox(height: 1),
            AnimatedDefaultTextStyle(
              duration: isReducedMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: subFg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              child: Text(count > 0 ? '$count' : '—', maxLines: 1),
            ),
            const SizedBox(height: 3),
            Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: isToday
                    ? (selected ? Colors.white : blue)
                    : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeColumn extends StatelessWidget {
  const _TimeColumn({
    required this.startTime,
    required this.endTime,
    required this.use24Hour,
  });

  final String startTime;
  final String endTime;
  final bool use24Hour;

  @override
  Widget build(BuildContext context) {
    final secondary = CuPalette.secondaryLabel(context);
    if (use24Hour) {
      return SizedBox(
        width: 68,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              formatClassTime(startTime, use24Hour: true),
              maxLines: 1,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15,
                letterSpacing: -0.3,
                color: CuPalette.label(context),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              formatClassTime(endTime, use24Hour: true),
              maxLines: 1,
              style: TextStyle(
                fontSize: 12,
                color: secondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    final startNoPeriod = formatClassTime(
      startTime,
      use24Hour: false,
      includePeriod: false,
    );
    final startPeriod = formatPeriodToken(startTime);
    final endFull = formatClassTime(endTime, use24Hour: false);

    return SizedBox(
      width: 68,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  startNoPeriod,
                  maxLines: 1,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    letterSpacing: -0.3,
                    color: CuPalette.label(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 2.5),
                Text(
                  startPeriod,
                  maxLines: 1,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 10,
                    color: secondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              endFull,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                color: secondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
