import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/widgets/unify_motion.dart';
import '../../timetable/timetable_helpers.dart';

enum _HistoryFilter { all, present, absent, dlMl }

class SubjectHistoryTab extends StatefulWidget {
  const SubjectHistoryTab({
    super.key,
    required this.lectures,
    required this.use24Hour,
  });

  final List<LectureEntry> lectures;
  final bool use24Hour;

  @override
  State<SubjectHistoryTab> createState() => _SubjectHistoryTabState();
}

class _SubjectHistoryTabState extends State<SubjectHistoryTab> {
  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  late DateTime _visibleMonth;
  DateTime? _selectedDate;
  _HistoryFilter _filter = _HistoryFilter.all;
  int _monthDirection = 1;

  @override
  void initState() {
    super.initState();
    final latest = _latestLectureDate(widget.lectures) ?? DateTime.now();
    _visibleMonth = DateTime(latest.year, latest.month, 1);
    _selectedDate = DateTime(latest.year, latest.month, latest.day);
  }

  DateTime? _latestLectureDate(List<LectureEntry> entries) {
    if (entries.isEmpty) return null;
    DateTime? best;
    for (final e in entries) {
      final dt = DateTime.tryParse(e.date);
      if (dt != null && (best == null || dt.isAfter(best))) {
        best = dt;
      }
    }
    return best;
  }

  bool _matchesFilter(LectureEntry entry) => switch (_filter) {
        _HistoryFilter.all => true,
        _HistoryFilter.present => entry.status == LectureStatus.present,
        _HistoryFilter.absent => entry.status == LectureStatus.absent,
        _HistoryFilter.dlMl =>
          entry.status == LectureStatus.dutyLeave ||
              entry.status == LectureStatus.medicalLeave,
      };

  Color _statusColor(BuildContext context, LectureStatus status) =>
      switch (status) {
        LectureStatus.present => CuPalette.green(context),
        LectureStatus.absent => CuPalette.red(context),
        LectureStatus.dutyLeave ||
        LectureStatus.medicalLeave =>
          CuPalette.blue(context),
        LectureStatus.holiday => CuPalette.tertiaryLabel(context),
      };

  String _statusLabel(LectureStatus status) => switch (status) {
        LectureStatus.present => 'Present',
        LectureStatus.absent => 'Absent',
        LectureStatus.dutyLeave => 'DL',
        LectureStatus.medicalLeave => 'ML',
        LectureStatus.holiday => 'Holiday',
      };

  String _formatSlotRange(String raw) {
    final parts = raw.split(RegExp(r'\s*[-–]\s*'));
    if (parts.length == 2 && parts[0].contains(':') && parts[1].contains(':')) {
      return formatTimeRange(parts[0], parts[1], use24Hour: widget.use24Hour);
    }
    if (raw.contains(':')) {
      return formatClassTime(raw, use24Hour: widget.use24Hour);
    }
    return raw;
  }

  String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (widget.lectures.isEmpty) {
      return const CuGroupedCard(
        padding: EdgeInsets.all(24),
        child: EmptyHint(
          icon: Icons.event_busy_outlined,
          title: 'No lecture history recorded yet',
          subtitle: 'Date-wise attendance records will appear here after sync.',
        ),
      );
    }

    final byDate = <String, List<LectureEntry>>{};
    for (final e in widget.lectures) {
      byDate.putIfAbsent(e.date, () => []).add(e);
    }

    final presentCount =
        widget.lectures.where((e) => e.status == LectureStatus.present).length;
    final absentCount =
        widget.lectures.where((e) => e.status == LectureStatus.absent).length;
    final dlMlCount = widget.lectures
        .where((e) =>
            e.status == LectureStatus.dutyLeave ||
            e.status == LectureStatus.medicalLeave)
        .length;

    final firstOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth =
        DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    final leadingBlanks = firstOfMonth.weekday - 1; // Mon = 0 .. Sun = 6
    final totalCells = ((leadingBlanks + daysInMonth + 6) ~/ 7) * 7;

    final selectedIso = _selectedDate != null ? _isoDate(_selectedDate!) : '';
    final selectedEntries = (byDate[selectedIso] ?? const <LectureEntry>[])
        .where(_matchesFilter)
        .toList();
    final blue = CuPalette.blue(context);
    final monthTitle = DateFormat('MMMM yyyy').format(_visibleMonth);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CuGroupedCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Month Switcher Header
              Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _monthDirection = -1;
                        _visibleMonth = DateTime(
                          _visibleMonth.year,
                          _visibleMonth.month - 1,
                          1,
                        );
                      });
                    },
                    icon: Icon(Icons.chevron_left_rounded, color: blue),
                  ),
                  Expanded(
                    child: Text(
                      monthTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _monthDirection = 1;
                        _visibleMonth = DateTime(
                          _visibleMonth.year,
                          _visibleMonth.month + 1,
                          1,
                        );
                      });
                    },
                    icon: Icon(Icons.chevron_right_rounded, color: blue),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Filter Chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _FilterChipPill(
                    label: 'All',
                    selected: _filter == _HistoryFilter.all,
                    onTap: () => setState(() => _filter = _HistoryFilter.all),
                  ),
                  _FilterChipPill(
                    label: 'Present',
                    selected: _filter == _HistoryFilter.present,
                    onTap: () =>
                        setState(() => _filter = _HistoryFilter.present),
                  ),
                  _FilterChipPill(
                    label: 'Absent',
                    selected: _filter == _HistoryFilter.absent,
                    onTap: () =>
                        setState(() => _filter = _HistoryFilter.absent),
                  ),
                  _FilterChipPill(
                    label: 'DL / ML',
                    selected: _filter == _HistoryFilter.dlMl,
                    onTap: () => setState(() => _filter = _HistoryFilter.dlMl),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Weekday Headers
              Row(
                children: [
                  for (final wd in _weekdays)
                    Expanded(
                      child: Text(
                        wd,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: CuPalette.tertiaryLabel(context),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),

              // 7-Column Calendar Dot Grid (directional slide between months)
              CuDirectionalSwitch(
                direction: _monthDirection,
                duration: const Duration(milliseconds: 220),
                child: GridView.builder(
                  key: ValueKey('hist-grid-$monthTitle'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: totalCells,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                    mainAxisExtent: 42,
                  ),
                  itemBuilder: (_, idx) {
                    final dayNum = idx - leadingBlanks + 1;
                    if (dayNum < 1 || dayNum > daysInMonth) {
                      return const SizedBox.shrink();
                    }
                    final dt =
                        DateTime(_visibleMonth.year, _visibleMonth.month, dayNum);
                    final iso = _isoDate(dt);
                    final isSelected = selectedIso == iso;
                    final dayEntries =
                        (byDate[iso] ?? const <LectureEntry>[]).where(_matchesFilter).toList();
                    final dots = dayEntries
                        .take(3)
                        .map((e) => _statusColor(context, e.status))
                        .toList();

                    return CuPressable(
                      scaleDown: 0.90,
                      enableHaptic: true,
                      onTap: () => setState(() => _selectedDate = dt),
                      child: Container(
                        margin: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: isSelected
                              ? Border.all(color: blue, width: 1.5)
                              : null,
                          color: isSelected
                              ? blue.withValues(alpha: 0.10)
                              : Colors.transparent,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '$dayNum',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isSelected || dots.isNotEmpty
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isSelected
                                    ? blue
                                    : CuPalette.label(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (dots.isEmpty)
                                  const SizedBox(height: 5)
                                else
                                  for (var d = 0; d < dots.length; d++) ...[
                                    Container(
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: dots[d],
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    if (d < dots.length - 1)
                                      const SizedBox(width: 2.5),
                                  ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Divider(height: 0.6, color: CuPalette.separator(context)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _LegendCount(
                    label: 'Present ($presentCount)',
                    color: CuPalette.green(context),
                  ),
                  _LegendCount(
                    label: 'Absent ($absentCount)',
                    color: CuPalette.red(context),
                  ),
                  _LegendCount(
                    label: 'DL / ML ($dlMlCount)',
                    color: CuPalette.blue(context),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (_selectedDate != null) ...[
          CuSectionHeader(
            title:
                '${DateFormat('MMM d').format(_selectedDate!).toUpperCase()} · ${selectedEntries.length} ${selectedEntries.length == 1 ? 'CLASS' : 'CLASSES'}',
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          ),
          if (selectedEntries.isEmpty)
            const CuGroupedCard(
              padding: EdgeInsets.all(16),
              child: Text(
                'No matching sessions recorded for this day.',
                style: TextStyle(fontSize: 13),
              ),
            )
          else
            CuInsetGroupedList(
              dividerIndent: 16,
              children: [
                for (final e in selectedEntries)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _formatSlotRange(e.timeSlot),
                                style: CuType.rowTitle.copyWith(
                                  fontSize: 14.5,
                                  color: CuPalette.label(context),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (e.topic.isNotEmpty || e.room.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    if (e.topic.isNotEmpty) e.topic,
                                    if (e.room.isNotEmpty)
                                      formatRoomLabel(e.room),
                                  ].join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: CuPalette.secondaryLabel(context),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label: _statusLabel(e.status),
                          color: _statusColor(context, e.status),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final blue = CuPalette.blue(context);
    return Material(
      color: selected
          ? blue
          : CuPalette.secondaryFill(context)
              .withValues(alpha: CuPalette.isDark(context) ? 0.8 : 0.65),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : CuPalette.label(context),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendCount extends StatelessWidget {
  const _LegendCount({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: CuPalette.secondaryLabel(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
}
