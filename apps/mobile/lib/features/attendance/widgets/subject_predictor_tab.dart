import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../timetable/timetable_helpers.dart';
import '../attendance_helpers.dart';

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
    required this.onToggleLecture,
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
  final ValueChanged<UpcomingLecture> onToggleLecture;
  final VoidCallback onResetLectures;
  final ValueChanged<int> onExtraAttendChanged;
  final ValueChanged<int> onExtraSkipChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final now = DateTime.now();
    final upcoming = generateUpcomingLectures(
      subject: subject,
      timetable: timetable,
      startDate: now,
      horizonDays: horizonDays,
      holidayDates: holidayDates,
    );
    final hasTimetable = upcoming.isNotEmpty;
    final goal = goalPercent.toDouble();

    final PredictorProjection proj;
    if (hasTimetable) {
      proj = computePredictorProjection(
        subject: subject,
        lectures: upcoming,
        overrides: overrides,
        goalPercent: goalPercent,
      );
    } else {
      final del = subject.delivered + extraAttend + extraSkip;
      final eff = subject.effectiveAttended + extraAttend;
      final pct = del <= 0 ? 0.0 : (eff / del) * 100.0;
      proj = PredictorProjection(
        presentCount: extraAttend,
        absentCount: extraSkip,
        leaveCount: 0,
        projectedAttended: eff,
        projectedDelivered: del,
        projectedPercentage: pct,
        safeToSkipAfter: AttendancePredictor.safeToSkip(
          effectiveAttended: eff,
          delivered: del,
          targetPercent: goal,
        ),
        mustAttendAfter: AttendancePredictor.mustAttend(
          effectiveAttended: eff,
          delivered: del,
          targetPercent: goal,
        ),
      );
    }

    final horizonEnd = now.add(Duration(days: horizonDays));
    final tillLabel = 'Till ${DateFormat('MMM d').format(horizonEnd)}';

    final Color gaugeColor;
    final String verdict;
    if (proj.projectedDelivered <= 0) {
      gaugeColor = CuPalette.secondaryLabel(context);
      verdict = 'No classes delivered yet in this window';
    } else if (proj.projectedPercentage < goal) {
      gaugeColor = CuPalette.red(context);
      verdict =
          'Attend ${proj.mustAttendAfter} consecutive class${proj.mustAttendAfter == 1 ? '' : 'es'} to reach $goalPercent%';
    } else if (proj.safeToSkipAfter == 0) {
      gaugeColor = CuPalette.orange(context);
      verdict = 'At $goalPercent% goal — attend next class to stay safe';
    } else {
      gaugeColor = CuPalette.green(context);
      verdict =
          'Safe — can skip ${proj.safeToSkipAfter} more class${proj.safeToSkipAfter == 1 ? '' : 'es'}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Hero Semi-Circular Arc Gauge Card
        CuGroupedCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 134,
                    height: 114,
                    child: _SemiArcGauge(
                      percent: hideValues ? 0.0 : proj.projectedPercentage,
                      goalPercent: goal,
                      color: hideValues
                          ? CuPalette.secondaryFill(context)
                          : gaugeColor,
                      labelText: hideValues
                          ? '•••%'
                          : (proj.projectedDelivered <= 0
                              ? '—'
                              : '${proj.projectedPercentage.toStringAsFixed(1)}%'),
                      goalLabel: '$goalPercent%',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CounterPill(
                          label: 'Present ${proj.presentCount}',
                          color: CuPalette.green(context),
                        ),
                        const SizedBox(height: 6),
                        _CounterPill(
                          label: 'Absent ${proj.absentCount}',
                          color: CuPalette.red(context),
                        ),
                        const SizedBox(height: 6),
                        _CounterPill(
                          label: 'Leave ${proj.leaveCount}',
                          color: CuPalette.blue(context),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          tillLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: (hideValues
                          ? CuPalette.secondaryFill(context)
                          : gaugeColor)
                      .withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  hideValues ? 'Privacy mode active — forecast hidden' : verdict,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: hideValues
                        ? CuPalette.secondaryLabel(context)
                        : gaugeColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Horizon Slider (7–30 days)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Next $horizonDays days',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: CuPalette.label(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Forecast window',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                ],
              ),
              Slider(
                value: horizonDays.clamp(7, 30).toDouble(),
                min: 7,
                max: 30,
                divisions: 23,
                activeColor: CuPalette.blue(context),
                onChanged: (v) => onHorizonChanged(v.round()),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _TickLabel('7 days'),
                      SizedBox(width: 18),
                      _TickLabel('14 days'),
                      SizedBox(width: 18),
                      _TickLabel('21 days'),
                      SizedBox(width: 18),
                      _TickLabel('30 days'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Upcoming Lectures or Stepper Fallback
        if (hasTimetable) ...[
          CuSectionHeader(
            title: 'Upcoming Lectures',
            padding: const EdgeInsets.fromLTRB(4, 16, 0, 4),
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
          for (final lec in upcoming)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _UpcomingLectureCard(
                lecture: lec,
                status: overrides[lec.id] ?? lec.status,
                use24Hour: use24Hour,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onToggleLecture(lec);
                },
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Text(
              'Tap any class to toggle Present · Absent · Leave',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: CuPalette.tertiaryLabel(context),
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

class _SemiArcGauge extends StatelessWidget {
  const _SemiArcGauge({
    required this.percent,
    required this.goalPercent,
    required this.color,
    required this.labelText,
    required this.goalLabel,
  });

  final double percent;
  final double goalPercent;
  final Color color;
  final String labelText;
  final String goalLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final track = CuPalette.secondaryFill(context);
    final tickColor = isDark
        ? Colors.white.withValues(alpha: 0.85)
        : Colors.black.withValues(alpha: 0.65);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: (percent / 100.0).clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      builder: (_, animProgress, __) => CustomPaint(
        painter: _SemiArcPainter(
          progress: animProgress,
          goalFraction: (goalPercent / 100.0).clamp(0.0, 1.0),
          color: color,
          trackColor: track,
          tickColor: tickColor,
          goalLabel: goalLabel,
          goalTextColor: CuPalette.secondaryLabel(context),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  labelText,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: CuPalette.label(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  'Percent',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SemiArcPainter extends CustomPainter {
  _SemiArcPainter({
    required this.progress,
    required this.goalFraction,
    required this.color,
    required this.trackColor,
    required this.tickColor,
    required this.goalLabel,
    required this.goalTextColor,
  });

  final double progress;
  final double goalFraction;
  final Color color;
  final Color trackColor;
  final Color tickColor;
  final String goalLabel;
  final Color goalTextColor;

  @override
  void paint(Canvas canvas, Size size) {
    const startAngle = 160 * math.pi / 180;
    const sweepTotal = 220 * math.pi / 180;
    const strokeW = 11.0;

    final center = Offset(size.width / 2, size.height * 0.56);
    final radius = math.min(size.width / 2 - 14, size.height * 0.56 - 14);
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      rect,
      startAngle,
      sweepTotal,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round,
    );

    if (progress > 0.005) {
      canvas.drawArc(
        rect,
        startAngle,
        sweepTotal * progress,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round,
      );
    }

    // Target tick mark along arc
    final tickAngle = startAngle + sweepTotal * goalFraction;
    final pIn = Offset(
      center.dx + math.cos(tickAngle) * (radius - strokeW * 0.72),
      center.dy + math.sin(tickAngle) * (radius - strokeW * 0.72),
    );
    final pOut = Offset(
      center.dx + math.cos(tickAngle) * (radius + strokeW * 0.72),
      center.dy + math.sin(tickAngle) * (radius + strokeW * 0.72),
    );
    canvas.drawLine(
      pIn,
      pOut,
      Paint()
        ..color = tickColor
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    final tp = TextPainter(
      text: TextSpan(
        text: goalLabel,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: goalTextColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final labelPos = Offset(
      center.dx + math.cos(tickAngle) * (radius + strokeW * 1.45) - tp.width / 2,
      center.dy + math.sin(tickAngle) * (radius + strokeW * 1.45) - tp.height / 2,
    );
    tp.paint(canvas, labelPos);
  }

  @override
  bool shouldRepaint(covariant _SemiArcPainter old) =>
      old.progress != progress ||
      old.goalFraction != goalFraction ||
      old.color != color ||
      old.goalLabel != goalLabel;
}

class _UpcomingLectureCard extends StatelessWidget {
  const _UpcomingLectureCard({
    required this.lecture,
    required this.status,
    required this.use24Hour,
    required this.onTap,
  });

  final UpcomingLecture lecture;
  final UpcomingLectureStatus status;
  final bool use24Hour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final (Color color, IconData icon, String label) = switch (status) {
      UpcomingLectureStatus.present => (
          CuPalette.green(context),
          Icons.check_rounded,
          'Present',
        ),
      UpcomingLectureStatus.absent => (
          CuPalette.red(context),
          Icons.close_rounded,
          'Absent',
        ),
      UpcomingLectureStatus.leave => (
          CuPalette.blue(context),
          Icons.event_available_rounded,
          'Leave',
        ),
    };

    final bg = color.withValues(alpha: isDark ? 0.14 : 0.08);
    final dateStr = DateFormat('EEE, MMM d').format(lecture.date);
    final timeRange = formatTimeRange(
      lecture.slot.startTime,
      lecture.slot.endTime,
      use24Hour: use24Hour,
    );
    final room = formatRoomLabel(lecture.slot.room);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: color.withValues(alpha: isDark ? 0.32 : 0.20),
          width: 0.7,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: isDark ? 0.25 : 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 17, color: color),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          dateStr,
                          style: CuType.rowTitle.copyWith(
                            fontSize: 14,
                            color: CuPalette.label(context),
                          ),
                        ),
                        if (lecture.slotCount > 1) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: CuPalette.cardBg(context)
                                  .withValues(alpha: 0.8),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${lecture.slotCount} slots',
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
                    const SizedBox(height: 2),
                    Text(
                      '$timeRange · $room',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: CuPalette.secondaryLabel(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: label, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

class _CounterPill extends StatelessWidget {
  const _CounterPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: CuPalette.isDark(context) ? 0.2 : 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6.5,
              height: 6.5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
}

class _TickLabel extends StatelessWidget {
  const _TickLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          color: CuPalette.tertiaryLabel(context),
        ),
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
