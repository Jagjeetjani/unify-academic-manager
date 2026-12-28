import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/widgets/unify_motion.dart';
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

    final String statusText;
    final Color statusColor;
    if (hideValues) {
      statusText = 'Hidden';
      statusColor = CuPalette.secondaryLabel(context);
    } else if (!hasClasses) {
      statusText = 'No classes yet';
      statusColor = CuPalette.secondaryLabel(context);
    } else if (series.firstHitGoalPoint != null) {
      final p = series.firstHitGoalPoint!;
      statusText =
          'Hits $goalPercent% · ${DateFormat('MMM d').format(p.occurrence.date)}';
      statusColor = CuPalette.green(context);
    } else if (series.firstDropBelowGoalPoint != null) {
      final p = series.firstDropBelowGoalPoint!;
      statusText =
          'Below $goalPercent% · ${DateFormat('MMM d').format(p.occurrence.date)}';
      statusColor = CuPalette.red(context);
    } else if (series.endPercent >= goal) {
      statusText = series.projectedSafeSkip > 0
          ? 'Safe · Skip ${series.projectedSafeSkip} more'
          : 'At $goalPercent% goal';
      statusColor = CuPalette.green(context);
    } else {
      final recovering = series.endPercent > series.startPercent + 0.05;
      statusText = horizonDays == 0
          ? 'Need ${series.projectedNeedToRecover} more to reach $goalPercent%'
          : 'Need ${series.projectedNeedToRecover} more after ${DateFormat('MMM d').format(horizonEnd)}';
      statusColor = recovering ? CuPalette.orange(context) : CuPalette.red(context);
    }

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
                  if (hideValues || series.finalDelivered <= 0)
                    Text(
                      metricText,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: CuPalette.label(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    )
                  else
                    CuAnimatedNumber(
                      value: series.endPercent,
                      builder: (_, endVal) => Text(
                        '${subject.delivered <= 0 ? '—' : '${series.startPercent.toStringAsFixed(1)}%'} → ${endVal.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: CuPalette.label(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  if (hideValues || !hasClasses)
                    StatusPill(label: deltaLabel, color: deltaColor)
                  else
                    CuAnimatedNumber(
                      value: delta,
                      builder: (_, dVal) => StatusPill(
                        label: dVal.abs() < 0.05
                            ? '0.0%'
                            : '${dVal >= 0 ? '+' : ''}${dVal.toStringAsFixed(1)}%',
                        color: deltaColor,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: isReducedMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(
                    alpha: CuPalette.isDark(context) ? 0.22 : 0.13,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Smooth Area Trajectory Chart (zero floating overlays)
              SizedBox(
                height: 150,
                width: double.infinity,
                child: _TrajectoryLineChart(
                  series: series,
                  goalPercent: goal,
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

class _TrajectoryLineChart extends StatefulWidget {
  const _TrajectoryLineChart({
    required this.series,
    required this.goalPercent,
    required this.hideValues,
    required this.hasClasses,
  });

  final TrajectorySeries series;
  final double goalPercent;
  final bool hideValues;
  final bool hasClasses;

  @override
  State<_TrajectoryLineChart> createState() => _TrajectoryLineChartState();
}

class _TrajectoryLineChartState extends State<_TrajectoryLineChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drawCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      if (isReducedMotion(context)) {
        _drawCtrl.value = 1.0;
      } else {
        _drawCtrl.forward();
      }
    }
  }

  @override
  void dispose() {
    _drawCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final goalLineColor = isDark
        ? Colors.white.withValues(alpha: 0.34)
        : Colors.black.withValues(alpha: 0.22);

    return AnimatedBuilder(
      animation: _drawCtrl,
      builder: (_, __) => CustomPaint(
        painter: _TrajectoryPainter(
          series: widget.series,
          goalPercent: widget.goalPercent,
          hideValues: widget.hideValues,
          hasClasses: widget.hasClasses,
          drawProgress: Curves.easeOutCubic.transform(_drawCtrl.value),
          isDark: isDark,
          cardBg: CuPalette.cardBg(context),
          labelColor: CuPalette.label(context),
          secondaryColor: CuPalette.secondaryLabel(context),
          green: CuPalette.green(context),
          orange: CuPalette.orange(context),
          red: CuPalette.red(context),
          blue: CuPalette.blue(context),
          goalLineColor: goalLineColor,
        ),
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
    required this.drawProgress,
    required this.isDark,
    required this.cardBg,
    required this.labelColor,
    required this.secondaryColor,
    required this.green,
    required this.orange,
    required this.red,
    required this.blue,
    required this.goalLineColor,
  });

  final TrajectorySeries series;
  final double goalPercent;
  final bool hideValues;
  final bool hasClasses;
  final double drawProgress;
  final bool isDark;
  final Color cardBg;
  final Color labelColor;
  final Color secondaryColor;
  final Color green;
  final Color orange;
  final Color red;
  final Color blue;
  final Color goalLineColor;

  /// Builds a Fritsch-Carlson monotone cubic spline through [pts] so flat
  /// segments (like neutral Leave classes) never overshoot or ripple.
  Path _buildMonotonePath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    final n = pts.length;
    if (n == 2) {
      path.lineTo(pts[1].dx, pts[1].dy);
      return path;
    }

    final deltas = List<double>.filled(n - 1, 0.0);
    for (var i = 0; i < n - 1; i++) {
      final dx = pts[i + 1].dx - pts[i].dx;
      deltas[i] = dx.abs() < 1e-6 ? 0.0 : (pts[i + 1].dy - pts[i].dy) / dx;
    }

    final tangents = List<double>.filled(n, 0.0);
    tangents[0] = deltas[0];
    tangents[n - 1] = deltas[n - 2];
    for (var i = 1; i < n - 1; i++) {
      if (deltas[i - 1] * deltas[i] <= 0.0) {
        tangents[i] = 0.0;
      } else {
        tangents[i] = (deltas[i - 1] + deltas[i]) / 2.0;
      }
    }

    for (var i = 0; i < n - 1; i++) {
      final d = deltas[i];
      if (d.abs() < 1e-6) {
        tangents[i] = 0.0;
        tangents[i + 1] = 0.0;
      } else {
        final a = tangents[i] / d;
        final b = tangents[i + 1] / d;
        final sq = a * a + b * b;
        if (sq > 9.0) {
          final tau = 3.0 / math.sqrt(sq);
          tangents[i] = tau * a * d;
          tangents[i + 1] = tau * b * d;
        }
      }
    }

    for (var i = 0; i < n - 1; i++) {
      final dx = pts[i + 1].dx - pts[i].dx;
      final c1 = Offset(
        pts[i].dx + dx / 3.0,
        pts[i].dy + tangents[i] * dx / 3.0,
      );
      final c2 = Offset(
        pts[i + 1].dx - dx / 3.0,
        pts[i + 1].dy - tangents[i + 1] * dx / 3.0,
      );
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, pts[i + 1].dx, pts[i + 1].dy);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const padLeft = 10.0;
    const padRight = 10.0;
    const padTop = 20.0;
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
    var yMin = (minVal - 2.5).clamp(0.0, 100.0);
    var yMax = (maxVal + 2.5).clamp(0.0, 100.0);
    if (yMax - yMin < 8.0) {
      final mid = (minVal + maxVal) / 2.0;
      yMin = (mid - 4.0).clamp(0.0, 92.0);
      yMax = (yMin + 8.0).clamp(8.0, 100.0);
    }

    double yFor(double pct) {
      final frac = ((pct - yMin) / (yMax - yMin)).clamp(0.0, 1.0);
      return padTop + chartH * (1.0 - frac);
    }

    // Horizontal dashed goal line + muted top-left label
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
        text: '${goalPercent.round()}% Goal',
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: secondaryColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final goalLabelY = (goalY - goalTp.height - 4.0)
        .clamp(2.0, math.max(2.0, baseY - goalTp.height - 2.0))
        .toDouble();
    goalTp.paint(canvas, Offset(padLeft, goalLabelY));

    // X-axis baseline
    canvas.drawLine(
      Offset(padLeft, baseY),
      Offset(padLeft + chartW, baseY),
      Paint()
        ..color = goalLineColor.withValues(alpha: 0.45)
        ..strokeWidth = 0.7,
    );

    // Curve semantic color: Green (>= goal), Orange (recovering), Red (flat/falling below)
    final Color curveColor;
    if (series.endPercent >= goalPercent) {
      curveColor = green;
    } else if (series.endPercent > series.startPercent + 0.05) {
      curveColor = orange;
    } else {
      curveColor = red;
    }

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

    // Smooth monotone curve with one-shot PathMetrics left-to-right draw-in + area fade
    if (coords.length >= 2) {
      final linePath = _buildMonotonePath(coords);
      final t = drawProgress.clamp(0.0, 1.0);
      final fillPath = Path.from(linePath)
        ..lineTo(coords.last.dx, baseY)
        ..lineTo(coords.first.dx, baseY)
        ..close();

      final topAlpha = (isDark ? 0.24 : 0.18) * t;
      if (topAlpha > 0.005) {
        canvas.drawPath(
          fillPath,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                curveColor.withValues(alpha: topAlpha),
                curveColor.withValues(alpha: 0.0),
              ],
            ).createShader(Rect.fromLTRB(0, padTop, size.width, baseY)),
        );
      }

      final strokePaint = Paint()
        ..color = curveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (t >= 0.999) {
        canvas.drawPath(linePath, strokePaint);
      } else if (t > 0.005) {
        for (final metric in linePath.computeMetrics()) {
          canvas.drawPath(
            metric.extractPath(0.0, metric.length * t),
            strokePaint,
          );
        }
      }
    }

    void drawHaloDot(Offset c, Color color, double radius) {
      canvas.drawCircle(c, radius + 2.0, Paint()..color = cardBg);
      canvas.drawCircle(c, radius, Paint()..color = color);
    }

    // Selective meaningful intermediate dots only (skip normal Present classes)
    final hitGoalId = series.firstHitGoalPoint?.occurrence.id;
    for (var i = 1; i < coords.length - 1; i++) {
      final pt = series.points[i - 1];
      if (pt.occurrence.id == hitGoalId) {
        drawHaloDot(coords[i], green, 4.0);
      } else if (pt.status == UpcomingLectureStatus.absent) {
        drawHaloDot(coords[i], red, 4.0);
      } else if (pt.status == UpcomingLectureStatus.leave) {
        drawHaloDot(coords[i], blue, 4.0);
      }
    }

    // Start & end dots + collision-free tabular % labels
    if (coords.isNotEmpty) {
      drawHaloDot(
        coords.first,
        curveColor.withValues(alpha: 0.85),
        coords.length == 1 ? 4.5 : 3.5,
      );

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

      // Place start % on the opposite side of the curve slope and clear of top-left goal label
      final isRising = coords.length > 1 && coords[1].dy < coords.first.dy - 0.5;
      var startLy = isRising
          ? coords.first.dy + 7.0
          : coords.first.dy - startTp.height - 6.0;
      if (startLy > baseY - startTp.height - 2.0) {
        startLy = coords.first.dy - startTp.height - 6.0;
      } else if (startLy < 2.0) {
        startLy = coords.first.dy + 7.0;
      }
      final overlapsGoalLabel = coords.length > 1 &&
          (startLy - goalLabelY).abs() < startTp.height + 2.0;
      if (overlapsGoalLabel) {
        final below = coords.first.dy + 7.0;
        startLy = below <= baseY - startTp.height - 2.0
            ? below
            : math.max(2.0, goalLabelY - startTp.height - 2.0);
      }
      final startLx = (coords.length == 1
              ? coords.first.dx - startTp.width / 2.0
              : coords.first.dx)
          .clamp(padLeft, padLeft + chartW - startTp.width)
          .toDouble();
      startTp.paint(
        canvas,
        Offset(
          startLx,
          startLy.clamp(2.0, math.max(2.0, baseY - startTp.height - 2.0)).toDouble(),
        ),
      );

      if (coords.length > 1) {
        final lastStatus = series.points.last.status;
        final endColor = lastStatus == UpcomingLectureStatus.leave
            ? blue
            : (lastStatus == UpcomingLectureStatus.absent ? red : curveColor);
        drawHaloDot(coords.last, endColor, 4.5);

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

        // Right-aligned cleanly above the final endpoint dot
        var endLy = coords.last.dy - 18.0;
        if (endLy < 2.0) {
          endLy = coords.last.dy + 8.0;
        }
        final endLx = (coords.last.dx - endTp.width)
            .clamp(padLeft, size.width - padRight - endTp.width)
            .toDouble();
        endTp.paint(
          canvas,
          Offset(
            endLx,
            endLy.clamp(2.0, math.max(2.0, baseY - endTp.height - 2.0)).toDouble(),
          ),
        );
      }
    }

    // X-axis date labels: exactly 3 evenly spaced labels (Start, Middle, End) or Today
    final fmt = DateFormat('MMM d');
    TextPainter makeAxisTp(String text) => TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w500,
              color: secondaryColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

    if (series.points.isEmpty) {
      final tp = makeAxisTp('Today');
      tp.paint(canvas, Offset(xForIndex(0) - tp.width / 2.0, baseY + 6.0));
    } else if (series.points.length == 1) {
      final startTp = makeAxisTp('Today');
      final endTp = makeAxisTp(fmt.format(series.points.first.occurrence.date));
      startTp.paint(canvas, Offset(padLeft, baseY + 6.0));
      endTp.paint(canvas, Offset(padLeft + chartW - endTp.width, baseY + 6.0));
    } else if (series.points.length == 2) {
      final startTp = makeAxisTp(fmt.format(series.points.first.occurrence.date));
      final endTp = makeAxisTp(fmt.format(series.points.last.occurrence.date));
      startTp.paint(canvas, Offset(padLeft, baseY + 6.0));
      endTp.paint(canvas, Offset(padLeft + chartW - endTp.width, baseY + 6.0));
    } else {
      final midIdx = series.points.length ~/ 2;
      final startTp = makeAxisTp(fmt.format(series.points.first.occurrence.date));
      final midTp = makeAxisTp(fmt.format(series.points[midIdx].occurrence.date));
      final endTp = makeAxisTp(fmt.format(series.points.last.occurrence.date));

      final startLeft = padLeft;
      final endLeft = padLeft + chartW - endTp.width;
      final midLeft = (xForIndex(midIdx + 1) - midTp.width / 2.0)
          .clamp(startLeft + startTp.width + 8.0, endLeft - midTp.width - 8.0)
          .toDouble();

      startTp.paint(canvas, Offset(startLeft, baseY + 6.0));
      if (midLeft >= startLeft + startTp.width + 6.0 &&
          midLeft + midTp.width <= endLeft - 6.0) {
        midTp.paint(canvas, Offset(midLeft, baseY + 6.0));
      }
      endTp.paint(canvas, Offset(endLeft, baseY + 6.0));
    }
  }

  @override
  bool shouldRepaint(covariant _TrajectoryPainter old) =>
      old.series != series ||
      old.goalPercent != goalPercent ||
      old.hideValues != hideValues ||
      old.hasClasses != hasClasses ||
      old.drawProgress != drawProgress ||
      old.green != green ||
      old.orange != orange ||
      old.red != red ||
      old.blue != blue ||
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
