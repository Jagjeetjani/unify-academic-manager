import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';

class SubjectSimulatorTab extends StatelessWidget {
  const SubjectSimulatorTab({
    super.key,
    required this.subject,
    required this.timetable,
    required this.holidayDates,
    required this.goalPercent,
    required this.isCustomGoal,
    required this.extraAttend,
    required this.extraSkip,
    required this.hideValues,
    required this.onExtraAttendChanged,
    required this.onExtraSkipChanged,
    required this.onGoalChanged,
    required this.onResetGoal,
  });

  final SubjectAttendance subject;
  final List<TimetableSlot> timetable;
  final Set<String> holidayDates;
  final int goalPercent;
  final bool isCustomGoal;
  final int extraAttend;
  final int extraSkip;
  final bool hideValues;
  final ValueChanged<int> onExtraAttendChanged;
  final ValueChanged<int> onExtraSkipChanged;
  final ValueChanged<int> onGoalChanged;
  final VoidCallback onResetGoal;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final goal = goalPercent.toDouble();
    final hasClasses = subject.delivered > 0;

    final sim = AttendancePredictor.simulate(
      subject: subject,
      timetable: timetable,
      targetPercent: goal,
      extraAttend: extraAttend,
      extraSkip: extraSkip,
      holidayDates: holidayDates,
    );
    final attendOnlyPct = (subject.delivered + extraAttend) <= 0
        ? 0.0
        : ((subject.effectiveAttended + extraAttend) /
                (subject.delivered + extraAttend)) *
            100.0;
    final attendDelta = hasClasses ? (attendOnlyPct - subject.percentage) : 0.0;

    final skipOnlyDel = subject.delivered + extraSkip;
    final skipOnlyPct =
        skipOnlyDel <= 0 ? 0.0 : (subject.effectiveAttended / skipOnlyDel) * 100.0;
    final needAfterSkipOnly = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: skipOnlyDel,
      targetPercent: goal,
    );

    final simColor = !hasClasses && extraAttend == 0 && extraSkip == 0
        ? CuPalette.secondaryLabel(context)
        : (sim.projectedPercentage >= goal
            ? CuPalette.green(context)
            : CuPalette.red(context));
    final curPct = hasClasses ? subject.percentage : 0.0;

    final skipPillText = hideValues
        ? 'Hidden'
        : (!hasClasses && extraSkip == 0
            ? '—'
            : (skipOnlyPct >= goal
                ? 'Safe to skip'
                : 'Need $needAfterSkipOnly for $goalPercent%'));
    final skipPillColor = hideValues
        ? CuPalette.secondaryLabel(context)
        : (skipOnlyPct >= goal
            ? CuPalette.green(context)
            : CuPalette.orange(context));

    final curNeed = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goal,
    );
    final curSkip = AttendancePredictor.safeToSkip(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goal,
    );

    final goalCallout = !hasClasses
        ? 'No classes delivered yet at $goalPercent% target.'
        : (subject.percentage < goal
            ? 'At $goalPercent% target: attend $curNeed consecutive class${curNeed == 1 ? '' : 'es'}'
            : (curSkip > 0
                ? 'Safe — can skip $curSkip class${curSkip == 1 ? '' : 'es'}'
                : 'Right at $goalPercent% goal — attend next class'));

    final summaryCaption = hideValues
        ? 'Privacy mode active — projections hidden'
        : (!hasClasses && extraAttend == 0 && extraSkip == 0
            ? 'Step + on Attend or Skip to simulate future classes.'
            : (sim.projectedPercentage >= goal
                ? 'Simulated ${sim.projectedPercentage.toStringAsFixed(1)}% reaches the $goalPercent% goal.'
                : 'Simulated ${sim.projectedPercentage.toStringAsFixed(1)}% is ${(goal - sim.projectedPercentage).toStringAsFixed(1)}% below the $goalPercent% goal.'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Attend & Skip Simulator Card
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'ATTEND & SKIP SIMULATOR',
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                  if (extraAttend > 0 || extraSkip > 0)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        onExtraAttendChanged(0);
                        onExtraSkipChanged(0);
                      },
                      child: const Text(
                        'Reset',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Attend Row
              _SimStepperRow(
                label: 'Attend next classes',
                valueText: '+$extraAttend',
                pillLabel: hideValues
                    ? 'Hidden'
                    : '${attendOnlyPct.toStringAsFixed(1)}% (${attendDelta >= 0 ? '+' : ''}${attendDelta.toStringAsFixed(1)}%)',
                pillColor: hideValues
                    ? CuPalette.secondaryLabel(context)
                    : CuPalette.green(context),
                onDecrement: extraAttend > 0
                    ? () => onExtraAttendChanged(extraAttend - 1)
                    : null,
                onIncrement: extraAttend < 40
                    ? () => onExtraAttendChanged(extraAttend + 1)
                    : null,
              ),
              const SizedBox(height: 12),
              Divider(height: 0.6, color: CuPalette.separator(context)),
              const SizedBox(height: 12),

              // Skip Row
              _SimStepperRow(
                label: 'Skip next classes',
                valueText: '$extraSkip',
                pillLabel: skipPillText,
                pillColor: skipPillColor,
                onDecrement:
                    extraSkip > 0 ? () => onExtraSkipChanged(extraSkip - 1) : null,
                onIncrement:
                    extraSkip < 40 ? () => onExtraSkipChanged(extraSkip + 1) : null,
              ),
              const SizedBox(height: 16),

              // Current vs Simulated Comparison Bar
              Row(
                children: [
                  Text(
                    'Current vs Simulated',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    hideValues
                        ? '••%'
                        : '${sim.projectedPercentage.toStringAsFixed(1)}% · $goalPercent% Target',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: hideValues
                          ? CuPalette.secondaryLabel(context)
                          : simColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              CuGoalTickProgressBar(
                progress: hideValues ? 0.0 : sim.projectedPercentage / 100.0,
                comparisonProgress: hideValues ? null : curPct / 100.0,
                comparisonColor: CuPalette.blue(context),
                goalPercent: goal,
                color: hideValues ? CuPalette.secondaryFill(context) : simColor,
                height: 8,
              ),
              const SizedBox(height: 8),
              Text(
                summaryCaption,
                style: TextStyle(
                  fontSize: 12.5,
                  color: CuPalette.secondaryLabel(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (!hideValues &&
                  sim.estimatedTargetDate != null &&
                  !sim.isSafe &&
                  hasClasses) ...[
                const SizedBox(height: 6),
                Text(
                  'At current timetable pace, attending all classes reaches $goalPercent% around '
                  '${sim.estimatedTargetDate!.day}/${sim.estimatedTargetDate!.month}/${sim.estimatedTargetDate!.year}.',
                  style: TextStyle(
                    fontSize: 12,
                    color: CuPalette.tertiaryLabel(context),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Target Goal Override Card
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TARGET GOAL OVERRIDE',
                style: CuType.kicker.copyWith(
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Per-Subject Goal',
                          style: CuType.rowTitle.copyWith(
                            color: CuPalette.label(context),
                          ),
                        ),
                        Text(
                          isCustomGoal ? 'Custom override' : 'Global default',
                          style: TextStyle(
                            fontSize: 12,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isCustomGoal)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        onResetGoal();
                      },
                      child: const Text(
                        'Reset',
                        style: TextStyle(fontSize: 12.5),
                      ),
                    ),
                  Text(
                    '$goalPercent%',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: CuPalette.blue(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              Slider(
                value: goalPercent.clamp(65, 90).toDouble(),
                min: 65,
                max: 90,
                divisions: 25,
                activeColor: CuPalette.blue(context),
                onChanged: (v) => onGoalChanged(v.round()),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _SliderTick('65%'),
                    _SliderTick('75%'),
                    _SliderTick('80%'),
                    _SliderTick('85%'),
                    _SliderTick('90%'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: (subject.percentage < goal && hasClasses
                          ? CuPalette.orange(context)
                          : CuPalette.green(context))
                      .withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  hideValues ? 'Privacy mode active' : goalCallout,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: hideValues
                        ? CuPalette.secondaryLabel(context)
                        : (subject.percentage < goal && hasClasses
                            ? CuPalette.orange(context)
                            : CuPalette.green(context)),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SimStepperRow extends StatelessWidget {
  const _SimStepperRow({
    required this.label,
    required this.valueText,
    required this.pillLabel,
    required this.pillColor,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final String valueText;
  final String pillLabel;
  final Color pillColor;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: CuType.rowTitle.copyWith(
                    fontSize: 14.5,
                    color: CuPalette.label(context),
                  ),
                ),
              ),
              _CircleStepperButton(
                icon: Icons.remove_rounded,
                onTap: onDecrement,
              ),
              SizedBox(
                width: 38,
                child: Text(
                  valueText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              _CircleStepperButton(
                icon: Icons.add_rounded,
                onTap: onIncrement,
              ),
            ],
          ),
          const SizedBox(height: 6),
          StatusPill(label: pillLabel, color: pillColor),
        ],
      );
}

class _CircleStepperButton extends StatelessWidget {
  const _CircleStepperButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fill = CuPalette.secondaryFill(context);
    return Material(
      color: fill,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        child: SizedBox(
          width: 30,
          height: 30,
          child: Icon(
            icon,
            size: 16,
            color: onTap == null
                ? CuPalette.tertiaryLabel(context)
                : CuPalette.label(context),
          ),
        ),
      ),
    );
  }
}

class _SliderTick extends StatelessWidget {
  const _SliderTick(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: CuPalette.tertiaryLabel(context),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
}
