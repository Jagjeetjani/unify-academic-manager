import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/services/academic_calendar_engine.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';

enum _CalendarFilter {
  all('All'),
  holiday('Holidays'),
  exam('Exams'),
  workingSaturday('Working Sat'),
  event('Events');

  const _CalendarFilter(this.label);
  final String label;

  bool matches(AcademicCalendarEvent e) => switch (this) {
        _CalendarFilter.all => true,
        _CalendarFilter.holiday => e.type == AcademicEventType.holiday,
        _CalendarFilter.exam => e.type == AcademicEventType.exam,
        _CalendarFilter.workingSaturday =>
          e.type == AcademicEventType.workingSaturday,
        _CalendarFilter.event => e.type == AcademicEventType.event,
      };
}

/// Dedicated OLED Academic Calendar & Holiday Countdown screen (`/calendar`).
class AcademicCalendarPage extends ConsumerStatefulWidget {
  const AcademicCalendarPage({super.key, this.nowOverride});

  /// Optional timestamp override for deterministic widget tests.
  final DateTime? nowOverride;

  @override
  ConsumerState<AcademicCalendarPage> createState() =>
      _AcademicCalendarPageState();
}

class _AcademicCalendarPageState extends ConsumerState<AcademicCalendarPage> {
  _CalendarFilter _filter = _CalendarFilter.all;

  Color _typeColor(BuildContext context, AcademicEventType type) =>
      switch (type) {
        AcademicEventType.holiday => CuPalette.green(context),
        AcademicEventType.exam => CuPalette.orange(context),
        AcademicEventType.workingSaturday => CuPalette.blue(context),
        AcademicEventType.event => CuPalette.secondaryLabel(context),
      };

  String _relativeLabel(AcademicCalendarEvent event, DateTime now) {
    final days = AcademicCalendarEngine.daysUntilEvent(event, now);
    if (days == 0) {
      return event.isMultiDay ? 'Now' : 'Today';
    }
    if (days > 0) return 'In ${days}d';
    return 'Passed';
  }

  String _dateRangeSubtitle(AcademicCalendarEvent event) {
    if (event.type == AcademicEventType.workingSaturday &&
        event.followsWeekdayName != null) {
      return 'Follows ${event.followsWeekdayName} Timetable';
    }
    if (event.isMultiDay) {
      return '${DateFormat('EEE, MMM d').format(event.startDay)} – ${DateFormat('EEE, MMM d').format(event.effectiveEndDay)}';
    }
    return DateFormat('EEEE, MMM d').format(event.startDay);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final calendar = state.academicCalendar;
    final now = widget.nowOverride ?? DateTime.now();
    final engine = AcademicCalendarEngine(calendar);
    final nextHoliday = engine.nextHoliday(now);
    final nextExam = engine.nextExam(now);

    final filtered = (calendar?.events ?? const <AcademicCalendarEvent>[])
        .where(_filter.matches)
        .toList();

    // Group chronologically by month ("January 2027").
    final grouped = <String, List<AcademicCalendarEvent>>{};
    for (final ev in filtered) {
      final key = DateFormat('MMMM yyyy').format(ev.startDay);
      grouped.putIfAbsent(key, () => []).add(ev);
    }

    final bottomPad =
        kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Academic Calendar'),
      ),
      body: calendar == null || !calendar.isValid
          ? const EmptyHint(
              icon: Icons.calendar_month_outlined,
              title: 'No calendar loaded',
              subtitle:
                  'Academic calendar events will appear once synced or bundled.',
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 6, 16, bottomPad),
              children: [
                if (calendar.semester.isNotEmpty ||
                    calendar.session.isNotEmpty) ...[
                  Text(
                    [
                      if (calendar.semester.isNotEmpty) calendar.semester,
                      if (calendar.session.isNotEmpty)
                        'AY ${calendar.session}',
                    ].join(' · '),
                    style: CuType.kicker.copyWith(
                      color: CuPalette.secondaryLabel(context),
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // Top Hero Countdown Card — side-by-side Holiday & Exam tiles
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _CountdownHeroTile(
                          kicker: 'NEXT HOLIDAY',
                          accent: CuPalette.green(context),
                          valueText: nextHoliday == null
                              ? '—'
                              : (nextHoliday.isToday
                                  ? 'Today'
                                  : '${nextHoliday.daysRemaining}d'),
                          title: nextHoliday?.event.title ?? 'None remaining',
                          subtitle: nextHoliday == null
                              ? 'Semester complete'
                              : DateFormat('EEE, MMM d')
                                  .format(nextHoliday.event.startDay),
                          badgeLabel: nextHoliday?.isLongWeekend == true
                              ? 'Long Weekend'
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _CountdownHeroTile(
                          kicker: 'NEXT EXAM',
                          accent: CuPalette.orange(context),
                          valueText: nextExam == null
                              ? '—'
                              : (nextExam.isOngoing
                                  ? 'Now'
                                  : '${nextExam.daysRemaining}d'),
                          title: nextExam?.event.title ?? 'None upcoming',
                          subtitle: nextExam == null
                              ? 'All clear'
                              : (nextExam.event.isMultiDay
                                  ? '${DateFormat('MMM d').format(nextExam.event.startDay)} – ${DateFormat('MMM d').format(nextExam.event.effectiveEndDay)}'
                                  : DateFormat('EEE, MMM d')
                                      .format(nextExam.event.startDay)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Filter Chips
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _CalendarFilter.values.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (ctx, i) {
                      final f = _CalendarFilter.values[i];
                      final selected = _filter == f;
                      final blue = CuPalette.blue(ctx);
                      return GestureDetector(
                        onTap: () {
                          if (_filter != f) {
                            HapticFeedback.selectionClick();
                            setState(() => _filter = f);
                          }
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? blue
                                : CuPalette.secondaryFill(ctx),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            f.label,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w600,
                              color: selected
                                  ? Colors.white
                                  : CuPalette.label(ctx),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),

                if (filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 32),
                    child: EmptyHint(
                      icon: Icons.event_busy_outlined,
                      title: 'No matching events',
                      subtitle: 'Try selecting another filter.',
                    ),
                  )
                else
                  for (final entry in grouped.entries) ...[
                    CuSectionHeader(
                      title: entry.key,
                      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                    ),
                    for (final ev in entry.value) ...[
                      Builder(
                        builder: (ctx) {
                          final days = AcademicCalendarEngine.daysUntilEvent(
                            ev,
                            now,
                          );
                          final passed = days < 0;
                          final typeColor = _typeColor(ctx, ev.type);
                          final isLong = ev.type == AcademicEventType.holiday &&
                              engine.isLongWeekendFor(ev);
                          final rel = _relativeLabel(ev, now);
                          final card = CuGroupedCard(
                            padding: const EdgeInsets.all(13),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                _DateBadge(event: ev, accent: typeColor),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        ev.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: CuType.rowTitle.copyWith(
                                          color: CuPalette.label(ctx),
                                          height: 1.2,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        _dateRangeSubtitle(ev),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color:
                                              CuPalette.secondaryLabel(ctx),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          StatusPill(
                                            label: ev.type.displayLabel,
                                            color: typeColor,
                                          ),
                                          if (isLong)
                                            StatusPill(
                                              label: 'Long Weekend',
                                              color: CuPalette.green(ctx),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  rel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: passed
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                    color: passed
                                        ? CuPalette.tertiaryLabel(ctx)
                                        : (days == 0
                                            ? typeColor
                                            : CuPalette.secondaryLabel(ctx)),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 9),
                            child: passed ? Opacity(opacity: 0.55, child: card) : card,
                          );
                        },
                      ),
                    ],
                  ],
              ],
            ),
    );
  }
}

class _CountdownHeroTile extends StatelessWidget {
  const _CountdownHeroTile({
    required this.kicker,
    required this.accent,
    required this.valueText,
    required this.title,
    required this.subtitle,
    this.badgeLabel,
  });

  final String kicker;
  final Color accent;
  final String valueText;
  final String title;
  final String subtitle;
  final String? badgeLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    return CuGroupedCard(
      padding: const EdgeInsets.all(14),
      borderColor: accent.withValues(alpha: isDark ? 0.35 : 0.22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            kicker,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: CuType.kicker.copyWith(color: accent),
          ),
          const SizedBox(height: 6),
          Text(
            valueText,
            maxLines: 1,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
              color: CuPalette.label(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.2,
              color: CuPalette.label(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: CuPalette.secondaryLabel(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (badgeLabel != null) ...[
            const SizedBox(height: 7),
            StatusPill(label: badgeLabel!, color: accent),
          ],
        ],
      ),
    );
  }
}

class _DateBadge extends StatelessWidget {
  const _DateBadge({required this.event, required this.accent});

  final AcademicCalendarEvent event;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final month = DateFormat('MMM').format(event.startDay).toUpperCase();
    final dayLabel = event.isMultiDay &&
            event.startDay.month == event.effectiveEndDay.month
        ? '${event.startDay.day}–${event.effectiveEndDay.day}'
        : '${event.startDay.day}';
    return Container(
      width: 50,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            month,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: accent,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              dayLabel,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: CuPalette.label(context),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
