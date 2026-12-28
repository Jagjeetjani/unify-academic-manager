import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';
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

    final use24Hour = state.preferences.use24HourTime;
    final todayWd = DateTime.now().weekday;
    final todayName = todayWd >= 1 && todayWd <= 7
        ? _allWeekDays[todayWd - 1]
        : 'Mon';

    final dayRawSlots = snap.timetable
        .where((s) => s.dayOfWeek == _selectedDay)
        .toList()
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    final mergedSlots = mergeConsecutiveSlots(dayRawSlots);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Timetable'),
        actions: [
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
              await Share.share(ics, subject: 'CU Pulse Timetable (.ics)');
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
              child: Row(
                children: [
                  for (var i = 0; i < _days.length; i++) ...[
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
                            HapticFeedback.selectionClick();
                            setState(() => _selectedDay = _days[i]);
                          }
                        },
                      ),
                    ),
                    if (i < _days.length - 1) const SizedBox(width: 5),
                  ],
                ],
              ),
            ),
          ],
          Expanded(
            child: _weekMode
                ? _buildWeekOverview(snap.timetable, use24Hour: use24Hour)
                : _buildDaySchedule(mergedSlots, use24Hour: use24Hour),
          ),
        ],
      ),
    );
  }

  Widget _buildDaySchedule(
    List<MergedTimetableSlot> slots, {
    required bool use24Hour,
  }) {
    if (slots.isEmpty) {
      return EmptyHint(
        icon: Icons.weekend_outlined,
        title: 'No classes on $_selectedDay',
        subtitle: 'Free day',
      );
    }
    final bottomPad =
        kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
      itemCount: slots.length,
      itemBuilder: (ctx, i) {
        final slot = slots[i];
        final isDark = CuPalette.isDark(context);
        final color = CuPalette.sessionTypeColor(slot.sessionType, dark: isDark);
        final room = formatRoomLabel(slot.room);
        final group = formatGroupLabel(slot.group);
        final metaParts = [
          room,
          if (slot.teacherName.trim().isNotEmpty) slot.teacherName.trim(),
          if (group.isNotEmpty) group,
        ].join(' · ');

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: CuGroupedCard(
            padding: const EdgeInsets.all(14),
            child: Row(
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
                    color: color,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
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
                                  color: CuPalette.secondaryLabel(context),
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
                                color: CuPalette.secondaryFill(context),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${slot.slotCount} slots',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: CuPalette.secondaryLabel(context),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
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
                    ],
                  ),
                ),
              ],
            ),
          ),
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
        final merged = mergeConsecutiveSlots(rawSlots);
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
                if (merged.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: merged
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
                                '${s.subjectName.split(" ").first} (${formatRoomLabel(s.room)})'
                                '${s.isMerged ? " · ${s.slotCount}×" : ""}',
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
    final isDark = CuPalette.isDark(context);
    final blue = CuPalette.blue(context);
    final bg = selected
        ? blue
        : CuPalette.cardBg(context);
    final border = selected
        ? Colors.transparent
        : (isDark ? CuPalette.cardBorder(context) : Colors.black.withValues(alpha: 0.06));
    final fg = selected ? Colors.white : CuPalette.label(context);
    final subFg = selected
        ? Colors.white.withValues(alpha: 0.85)
        : CuPalette.secondaryLabel(context);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: border == Colors.transparent
            ? BorderSide.none
            : BorderSide(color: border, width: 0.6),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                day,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                count > 0 ? '$count' : '—',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: subFg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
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
