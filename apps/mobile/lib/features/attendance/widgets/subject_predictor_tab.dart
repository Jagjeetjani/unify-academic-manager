import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../timetable/timetable_helpers.dart';
import '../attendance_helpers.dart';
import 'horizon_ruler_scrubber.dart';

class SubjectPredictorTab extends StatelessWidget {
  const SubjectPredictorTab({
    super.key,
    required this.subject,
    required this.timetable,
    required this.holidayDates,
    required this.goalPercent,
    required this.horizonDays,
    required this.overrides,
    required this.extraAttend,
    required this.extraSkip,
    required this.use24Hour,
    required this.hideValues,
    required this.onHorizonChanged,
    required this.onSetLectureState,
    required this.onResetLectures,
    required this.onExtraAttendChanged,
    required this.onExtraSkipChanged,
  });

  final SubjectAttendance subject;
  final List<TimetableSlot> timetable;
  final Set<String> holidayDates;
  final int goalPercent;
  final int horizonDays;
  final Map<String, UpcomingLectureStatus> overrides;
  final int extraAttend;
  final int extraSkip;
  final bool use24Hour;
  final bool hideValues;
  final ValueChanged<int> onHorizonChanged;
  final void Function(UpcomingLecture lecture, UpcomingLectureStatus state)
      onSetLectureState;
  final VoidCallback onResetLectures;
  final ValueChanged<int> onExtraAttendChanged;
  final ValueChanged<int> onExtraSkipChanged;

  List<UpcomingLecture> _buildSyntheticFallback(DateTime now) {
    final out = <UpcomingLecture>[];
    final dummySlot = MergedTimetableSlot(
      entries: [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '09:00',
          endTime: '09:50',
          subjectCode: subject.subjectCode,
          subjectName: subject.subjectName,
          sessionType: subject.type,
        ),
      ],
      startMinutes: 540,
      endMinutes: 590,
      startTime: '09:00',
      endTime: '09:50',
    );
    var idx = 0;
    for (var i = 0; i < extraAttend; i++) {
      idx++;
      out.add(UpcomingLecture(
        id: 'syn_p_$i',
        date: now.add(Duration(days: idx)),
        dayOfWeek: 'Day',
        slot: dummySlot,
        status: UpcomingLectureStatus.present,
      ));
    }
    for (var i = 0; i < extraSkip; i++) {
      idx++;
      out.add(UpcomingLecture(
        id: 'syn_a_$i',
        date: now.add(Duration(days: idx)),
        dayOfWeek: 'Day',
        slot: dummySlot,
        status: UpcomingLectureStatus.absent,
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final hasWeekTimetable = generateUpcomingLectures(
      subject: subject,
      timetable: timetable,
      startDate: now,
      horizonDays: 7,
    ).isNotEmpty;
    final upcoming = generateUpcomingLectures(
      subject: subject,
      timetable: timetable,
      startDate: now,
      horizonDays: horizonDays,
      holidayDates: holidayDates,
    );
    final series = computeTrajectorySeries(
      subject: subject,
      occurrences: hasWeekTimetable ? upcoming : _buildSyntheticFallback(now),
      states: hasWeekTimetable ? overrides : const {},
      goalPercent: goalPercent,
    );

    final horizonEnd = now.add(Duration(days: horizonDays));
    final tillLabel =
        horizonDays == 0 ? 'Today' : 'Till ${DateFormat('MMM d').format(horizonEnd)}';
    final goal = goalPercent.toDouble();
    final hasClasses = subject.delivered > 0 || series.finalDelivered > 0;
    final delta = series.deltaPercent;
    final Color deltaColor;
    if (hideValues || !hasClasses || delta.abs() < 0.05) {
      deltaColor = CuPalette.secondaryLabel(context);
    } else if (delta > 0.05) {
      deltaColor = CuPalette.green(context);
    } else {
      deltaColor = CuPalette.red(context);
    }
    final deltaLabel = hideValues
        ? '••%'
        : (delta.abs() < 0.05
            ? '0.0%'
            : '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1)}%');

    final metricText = hideValues
        ? '•••% → •••%'
        : '${subject.delivered <= 0 ? '—' : '${series.startPercent.toStringAsFixed(1)}%'} → ${series.finalDelivered <= 0 ? '—' : '${series.endPercent.toStringAsFixed(1)}%'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Apple Stocks-Style Attendance Trajectory Card
        CuGroupedCard(
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'ATTENDANCE TRAJECTORY',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusPill(
                    label: tillLabel,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    metricText,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: CuPalette.label(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  StatusPill(label: deltaLabel, color: deltaColor),
                ],
              ),
              const SizedBox(height: 10),

              // Trajectory Line Chart
              SizedBox(
                height: 150,
                width: double.infinity,
                child: _TrajectoryLineChart(
                  series: series,
                  goalPercent: goal,
                  horizonDays: horizonDays,
                  horizonEnd: horizonEnd,
                  hideValues: hideValues,
                  hasClasses: hasClasses,
                ),
              ),
              const SizedBox(height: 10),

              // Precision Tick-Ruler Horizon Scrubber
              HorizonRulerScrubber(
                value: horizonDays.clamp(0, 30),
                onChanged: onHorizonChanged,
              ),
              const SizedBox(height: 10),

              // Compact 1-line count legend
              Center(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  children: [
                    _LegendItem(
                      label: '${series.presentSlots} Present',
                      color: CuPalette.green(context),
                    ),
                    _LegendItem(
                      label: '${series.absentSlots} Absent',
                      color: CuPalette.red(context),
                    ),
                    _LegendItem(
                      label: '${series.leaveSlots} Leave',
                      color: CuPalette.blue(context),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Scheduled Classes Inset Grouped List (or manual stepper fallback)
        if (hasWeekTimetable) ...[
          CuSectionHeader(
            title: 'Scheduled Classes',
            padding: const EdgeInsets.fromLTRB(4, 16, 0, 6),
            trailing: TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: CuPalette.blue(context),
              ),
              onPressed: overrides.isEmpty
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onResetLectures();
                    },
              child: const Text(
                'Reset',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          if (series.points.isNotEmpty)
            CuInsetGroupedList(
              dividerIndent: 14,
              children: [
                for (final pt in series.points)
                  _ScheduledClassRow(
                    point: pt,
                    goalPercent: goal,
                    use24Hour: use24Hour,
                    hideValues: hideValues,
                    onStateChanged: (st) => onSetLectureState(pt.occurrence, st),
                  ),
              ],
            )
          else
            CuGroupedCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              child: Text(
                'No classes in this window — scrub the ruler right to forecast upcoming days',
                style: TextStyle(
                  fontSize: 12.5,
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
            ),
        ] else ...[
          const CuSectionHeader(
            title: 'Manual Simulation',
            padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
          ),
          CuGroupedCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No upcoming timetable entries matched this subject — use steppers below.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
                const SizedBox(height: 12),
                _ManualStepperRow(
                  label: 'Attend next',
                  value: extraAttend,
                  color: CuPalette.green(context),
                  onChanged: onExtraAttendChanged,
                ),
                const SizedBox(height: 8),
                Divider(height: 0.6, color: CuPalette.separator(context)),
                const SizedBox(height: 8),
                _ManualStepperRow(
                  label: 'Skip next',
                  value: extraSkip,
                  color: CuPalette.red(context),
                  onChanged: onExtraSkipChanged,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TrajectoryLineChart extends StatelessWidget {
  const _TrajectoryLineChart({
    required this.series,
    required this.goalPercent,
    required this.horizonDays,
    required this.horizonEnd,
    required this.hideValues,
    required this.hasClasses,
  });

  final TrajectorySeries series;
  final double goalPercent;
  final int horizonDays;
  final DateTime horizonEnd;
  final bool hideValues;
  final bool hasClasses;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final green = CuPalette.green(context);
    final red = CuPalette.red(context);
    final blue = CuPalette.blue(context);
    final neutralLine = isDark
        ? Colors.white.withValues(alpha: 0.48)
        : Colors.black.withValues(alpha: 0.35);
    final goalLineColor = isDark
        ? Colors.white.withValues(alpha: 0.36)
        : Colors.black.withValues(alpha: 0.25);

    String calloutText;
    Color calloutColor;
    double? calloutPointIdx;

    if (!hasClasses) {
      calloutText = 'No classes yet';
      calloutColor = CuPalette.secondaryLabel(context);
    } else if (series.firstHitGoalPoint != null) {
      final p = series.firstHitGoalPoint!;
      calloutText =
          'Hits ${goalPercent.round()}% · ${DateFormat('MMM d').format(p.occurrence.date)}';
      calloutColor = green;
      calloutPointIdx = (series.points.indexOf(p) + 1).toDouble();
    } else if (series.firstDropBelowGoalPoint != null) {
      final p = series.firstDropBelowGoalPoint!;
      calloutText =
          'Below ${goalPercent.round()}% · ${DateFormat('MMM d').format(p.occurrence.date)}';
      calloutColor = red;
      calloutPointIdx = (series.points.indexOf(p) + 1).toDouble();
    } else if (series.endPercent >= goalPercent) {
      calloutText = series.projectedSafeSkip > 0
          ? 'Safe · Skip ${series.projectedSafeSkip} more'
          : 'At ${goalPercent.round()}% goal';
      calloutColor = green;
    } else {
      calloutText = horizonDays == 0
          ? 'Need ${series.projectedNeedToRecover} more to reach ${goalPercent.round()}%'
          : 'Need ${series.projectedNeedToRecover} more after ${DateFormat('MMM d').format(horizonEnd)}';
      calloutColor = red;
    }

    return CustomPaint(
      painter: _TrajectoryPainter(
        series: series,
        goalPercent: goalPercent,
        hideValues: hideValues,
        hasClasses: hasClasses,
        isDark: isDark,
        cardBg: CuPalette.cardBg(context),
        labelColor: CuPalette.label(context),
        secondaryColor: CuPalette.secondaryLabel(context),
        green: green,
        red: red,
        blue: blue,
        neutralLine: neutralLine,
        goalLineColor: goalLineColor,
        calloutText: hideValues ? 'Hidden' : calloutText,
        calloutColor: hideValues ? CuPalette.secondaryLabel(context) : calloutColor,
        calloutPointIdx: hideValues ? null : calloutPointIdx,
      ),
    );
  }
}

class _TrajectoryPainter extends CustomPainter {
  _TrajectoryPainter({
    required this.series,
    required this.goalPercent,
    required this.hideValues,
    required this.hasClasses,
    required this.isDark,
    required this.cardBg,
    required this.labelColor,
    required this.secondaryColor,
    required this.green,
    required this.red,
    required this.blue,
    required this.neutralLine,
    required this.goalLineColor,
    required this.calloutText,
    required this.calloutColor,
    required this.calloutPointIdx,
  });

  final TrajectorySeries series;
  final double goalPercent;
  final bool hideValues;
  final bool hasClasses;
  final bool isDark;
  final Color cardBg;
  final Color labelColor;
  final Color secondaryColor;
  final Color green;
  final Color red;
  final Color blue;
  final Color neutralLine;
  final Color goalLineColor;
  final String calloutText;
  final Color calloutColor;
  final double? calloutPointIdx;

  @override
  void paint(Canvas canvas, Size size) {
    const padLeft = 10.0;
    const padRight = 38.0;
    const padTop = 26.0;
    const padBottom = 22.0;
    final chartW = (size.width - padLeft - padRight).clamp(1.0, double.infinity);
    final chartH = (size.height - padTop - padBottom).clamp(1.0, double.infinity);
    final baseY = padTop + chartH;

    final values = <double>[
      if (series.finalDelivered > 0) series.startPercent,
      for (final p in series.points) p.runningPercent,
    ];
    if (values.isEmpty) values.add(goalPercent);

    final minVal = math.min(values.reduce(math.min), goalPercent);
    final maxVal = math.max(values.reduce(math.max), goalPercent);
    final yMin = (minVal - 4.0).clamp(0.0, 96.0);
    final yMax = (maxVal + 4.0).clamp(yMin + 4.0, 100.0);

    double yFor(double pct) {
      final frac = ((pct - yMin) / (yMax - yMin)).clamp(0.0, 1.0);
      return padTop + chartH * (1.0 - frac);
    }

    // Horizontal dashed goal line + right-side label
    final goalY = yFor(goalPercent);
    final dashPaint = Paint()
      ..color = goalLineColor
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    const dashLen = 4.5;
    const gapLen = 4.0;
    var dx = padLeft;
    while (dx < padLeft + chartW) {
      canvas.drawLine(
        Offset(dx, goalY),
        Offset(math.min(dx + dashLen, padLeft + chartW), goalY),
        dashPaint,
      );
      dx += dashLen + gapLen;
    }

    final goalTp = TextPainter(
      text: TextSpan(
        text: '${goalPercent.round()}%\nGoal',
        style: TextStyle(
          fontSize: 9.0,
          fontWeight: FontWeight.w600,
          color: secondaryColor,
          height: 1.15,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textAlign: TextAlign.left,
      textDirection: TextDirection.ltr,
    )..layout();
    goalTp.paint(
      canvas,
      Offset(
        padLeft + chartW + 5,
        (goalY - goalTp.height / 2).clamp(2.0, baseY - goalTp.height),
      ),
    );

    // X-axis baseline
    canvas.drawLine(
      Offset(padLeft, baseY),
      Offset(padLeft + chartW, baseY),
      Paint()
        ..color = goalLineColor.withValues(alpha: 0.45)
        ..strokeWidth = 0.7,
    );

    // Build plotted points: index 0 = start, 1..N = occurrences
    final coords = <Offset>[];
    final pcts = <double>[];
    final totalSteps = series.points.length;

    double xForIndex(int idx) => totalSteps <= 0
        ? padLeft + chartW / 2
        : padLeft + (idx / totalSteps) * chartW;

    if (!hideValues && hasClasses) {
      coords.add(Offset(xForIndex(0), yFor(series.startPercent)));
      pcts.add(series.startPercent);
      for (var i = 0; i < totalSteps; i++) {
        coords.add(Offset(xForIndex(i + 1), yFor(series.points[i].runningPercent)));
        pcts.add(series.points[i].runningPercent);
      }
    }

    // Crossing vertical hairline
    if (calloutPointIdx != null &&
        calloutPointIdx! >= 0 &&
        calloutPointIdx! < coords.length) {
      final cp = coords[calloutPointIdx!.toInt()];
      canvas.drawLine(
        Offset(cp.dx, padTop - 2),
        Offset(cp.dx, cp.dy),
        Paint()
          ..color = calloutColor.withValues(alpha: 0.45)
          ..strokeWidth = 1.0,
      );
    }

    // Polyline segments colored green when >= goal, soft red/neutral when below
    for (var i = 1; i < coords.length; i++) {
      final isAbove = pcts[i] >= goalPercent;
      final segColor = isAbove
          ? green
          : (pcts[i] < pcts[i - 1] ? red : neutralLine);
      canvas.drawLine(
        coords[i - 1],
        coords[i],
        Paint()
          ..color = segColor
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
    }

    // Intermediate dots (Leave occurrences rendered in Apple System Blue)
    for (var i = 1; i < coords.length - 1; i++) {
      final isLeave = series.points[i - 1].status == UpcomingLectureStatus.leave;
      final dotColor = isLeave
          ? blue
          : (pcts[i] >= goalPercent ? green : red);
      canvas.drawCircle(
        coords[i],
        3.2,
        Paint()..color = dotColor,
      );
    }

    // Start & end halo dots + tabular % labels
    if (coords.isNotEmpty) {
      void drawHaloDot(Offset c, Color color) {
        canvas.drawCircle(c, 5.5, Paint()..color = cardBg);
        canvas.drawCircle(c, 4.0, Paint()..color = color);
      }

      final startColor = pcts.first >= goalPercent ? green : red;
      drawHaloDot(coords.first, startColor);

      final startTp = TextPainter(
        text: TextSpan(
          text: '${pcts.first.toStringAsFixed(1)}%',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: labelColor,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final startLy = coords.first.dy > padTop + 18
          ? coords.first.dy - startTp.height - 6
          : coords.first.dy + 7;
      startTp.paint(
        canvas,
        Offset(
          (coords.length == 1
                  ? coords.first.dx - startTp.width / 2
                  : coords.first.dx)
              .clamp(2.0, padLeft + chartW - startTp.width)
              .toDouble(),
          startLy.clamp(padTop - 4, baseY - startTp.height - 2),
        ),
      );

      if (coords.length > 1) {
        final endIsLeave =
            series.points.last.status == UpcomingLectureStatus.leave;
        final endColor = endIsLeave
            ? blue
            : (pcts.last >= goalPercent ? green : red);
        drawHaloDot(coords.last, endColor);
        final endTp = TextPainter(
          text: TextSpan(
            text: '${pcts.last.toStringAsFixed(1)}%',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: endColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final endLy = coords.last.dy > padTop + 18
            ? coords.last.dy - endTp.height - 6
            : coords.last.dy + 7;
        endTp.paint(
          canvas,
          Offset(
            (coords.last.dx - endTp.width + 6)
                .clamp(2.0, size.width - endTp.width - 2),
            endLy.clamp(padTop - 4, baseY - endTp.height - 2),
          ),
        );
      }
    }

    // Callout badge pinned cleanly along top inside canvas (never clipped)
    final calloutTp = TextPainter(
      text: TextSpan(
        text: calloutText,
        style: TextStyle(
          fontSize: 10.0,
          fontWeight: FontWeight.w700,
          color: calloutColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final pillW = calloutTp.width + 14;
    final pillH = calloutTp.height + 5;
    final desiredX = calloutPointIdx != null &&
            calloutPointIdx! >= 0 &&
            calloutPointIdx! < coords.length
        ? coords[calloutPointIdx!.toInt()].dx - pillW / 2
        : padLeft + (chartW - pillW) / 2;
    final pillLeft = desiredX
        .clamp(padLeft, math.max(padLeft, padLeft + chartW - pillW))
        .toDouble();
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(pillLeft, 2, pillW, pillH),
      const Radius.circular(999),
    );
    canvas.drawRRect(
      pillRect,
      Paint()..color = calloutColor.withValues(alpha: isDark ? 0.22 : 0.13),
    );
    calloutTp.paint(canvas, Offset(pillLeft + 7, 4.5));

    // X-axis date labels (3–4 non-overlapping formatted labels, or Today when empty)
    if (series.points.isNotEmpty) {
      final fmt = DateFormat('MMM d');
      final indices = <int>{0};
      if (series.points.length >= 4) {
        indices.add(series.points.length ~/ 3);
        indices.add((series.points.length * 2) ~/ 3);
      } else if (series.points.length >= 3) {
        indices.add(1);
      }
      indices.add(series.points.length - 1);
      final sortedIdx = indices.toList()..sort();

      double lastRight = -100.0;
      for (final idx in sortedIdx) {
        final x = xForIndex(idx + 1);
        final tp = TextPainter(
          text: TextSpan(
            text: fmt.format(series.points[idx].occurrence.date),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w500,
              color: secondaryColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final left = (x - tp.width / 2)
            .clamp(2.0, math.max(2.0, size.width - 2.0 - tp.width))
            .toDouble();
        if (left > lastRight + 8.0) {
          tp.paint(canvas, Offset(left, baseY + 6));
          lastRight = left + tp.width;
        }
      }
    } else {
      final tp = TextPainter(
        text: TextSpan(
          text: 'Today',
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w500,
            color: secondaryColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(xForIndex(0) - tp.width / 2, baseY + 6));
    }
  }

  @override
  bool shouldRepaint(covariant _TrajectoryPainter old) =>
      old.series != series ||
      old.goalPercent != goalPercent ||
      old.hideValues != hideValues ||
      old.hasClasses != hasClasses ||
      old.blue != blue ||
      old.calloutText != calloutText ||
      old.isDark != isDark;
}

class _ScheduledClassRow extends StatelessWidget {
  const _ScheduledClassRow({
    required this.point,
    required this.goalPercent,
    required this.use24Hour,
    required this.hideValues,
    required this.onStateChanged,
  });

  final TrajectoryPoint point;
  final double goalPercent;
  final bool use24Hour;
  final bool hideValues;
  final ValueChanged<UpcomingLectureStatus> onStateChanged;

  @override
  Widget build(BuildContext context) {
    final occ = point.occurrence;
    final dateStr = DateFormat('EEE, MMM d').format(occ.date);
    final timeStr = formatClassTime(occ.slot.startTime, use24Hour: use24Hour);
    final room = formatRoomLabel(occ.slot.room);
    final pctColor = hideValues || point.runningDelivered <= 0
        ? CuPalette.secondaryLabel(context)
        : (point.runningPercent >= goalPercent
            ? CuPalette.green(context)
            : CuPalette.red(context));

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        dateStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: CuType.rowTitle.copyWith(
                          fontSize: 13.5,
                          color: CuPalette.label(context),
                        ),
                      ),
                    ),
                    if (occ.slotCount > 1) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: CuPalette.secondaryFill(context),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '${occ.slotCount} slots',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.secondaryLabel(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '$timeStr · $room',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 48,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                hideValues
                    ? '••%'
                    : (point.runningDelivered <= 0
                        ? '—'
                        : '${point.runningPercent.toStringAsFixed(1)}%'),
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: pctColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _PalSegmentedToggle(
            selected: point.status,
            onChanged: onStateChanged,
          ),
        ],
      ),
    );
  }
}

class _PalSegmentedToggle extends StatelessWidget {
  const _PalSegmentedToggle({
    required this.selected,
    required this.onChanged,
  });

  final UpcomingLectureStatus selected;
  final ValueChanged<UpcomingLectureStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    final track = CuPalette.secondaryFill(context);
    final items = <(UpcomingLectureStatus, String, Color)>[
      (UpcomingLectureStatus.present, 'P', CuPalette.green(context)),
      (UpcomingLectureStatus.absent, 'A', CuPalette.red(context)),
      (UpcomingLectureStatus.leave, 'L', CuPalette.blue(context)),
    ];

    return Container(
      width: 86,
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          for (final (st, letter, activeColor) in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (st != selected) {
                    HapticFeedback.selectionClick();
                    onChanged(st);
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: st == selected ? activeColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    letter,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: st == selected
                          ? Colors.white
                          : CuPalette.secondaryLabel(context),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.label, required this.color});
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

class _ManualStepperRow extends StatelessWidget {
  const _ManualStepperRow({
    required this.label,
    required this.value,
    required this.color,
    required this.onChanged,
  });

  final String label;
  final int value;
  final Color color;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: CuType.rowTitle.copyWith(fontSize: 14.5),
            ),
          ),
          IconButton.outlined(
            visualDensity: VisualDensity.compact,
            onPressed: value > 0
                ? () {
                    HapticFeedback.selectionClick();
                    onChanged(value - 1);
                  }
                : null,
            icon: const Icon(Icons.remove_rounded, size: 16),
          ),
          SizedBox(
            width: 34,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: color,
                fontSize: 15,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton.outlined(
            visualDensity: VisualDensity.compact,
            onPressed: value < 40
                ? () {
                    HapticFeedback.selectionClick();
                    onChanged(value + 1);
                  }
                : null,
            icon: const Icon(Icons.add_rounded, size: 16),
          ),
        ],
      );
}
