import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';

/// Semantic tint colors for letter-grade badges across Light, Dark & AMOLED.
Color letterGradeColor(BuildContext context, String rawGrade) {
  final isDark = CuPalette.isDark(context);
  return switch (rawGrade.trim().toUpperCase()) {
    'O' || 'A+' => isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
    'A' => CuPalette.green(context),
    'B+' || 'B' => CuPalette.blue(context),
    'C' || 'D' || 'P' => CuPalette.orange(context),
    'F' || 'I' || 'AB' => CuPalette.red(context),
    'Q' || 'PASS' || 'S' => CuPalette.teal(context),
    _ => CuPalette.secondaryLabel(context),
  };
}

bool isPassOnlyGrade(String rawGrade) {
  final g = rawGrade.trim().toUpperCase();
  return g == 'Q' || g == 'PASS' || g == 'S';
}

String formatCredits(double credits) {
  final rounded = credits.roundToDouble();
  if ((credits - rounded).abs() < 0.05) return rounded.toInt().toString();
  return credits.toStringAsFixed(1);
}

enum _StudioMode { simulate, target }

/// Collapsible Apple HIG "What-If & Target CGPA Studio" card (collapsed by default).
class GpaStudioCard extends StatefulWidget {
  const GpaStudioCard({
    super.key,
    required this.completedSemesters,
    required this.currentCgpa,
    required this.simCourses,
    required this.whatIfGrades,
    required this.blurred,
    required this.onGradeChanged,
  });

  final List<SemesterResult> completedSemesters;
  final double currentCgpa;
  final List<CourseInfo> simCourses;
  final Map<String, String> whatIfGrades;
  final bool blurred;
  final void Function(String courseCode, String grade) onGradeChanged;

  @override
  State<GpaStudioCard> createState() => _GpaStudioCardState();
}

class _GpaStudioCardState extends State<GpaStudioCard> {
  bool _expanded = false;
  late _StudioMode _mode = widget.simCourses.isNotEmpty
      ? _StudioMode.simulate
      : _StudioMode.target;
  double? _targetCgpa;
  int _nextCredits = 22;

  double _resolvedTargetCgpa() {
    if (_targetCgpa != null) return _targetCgpa!;
    if (widget.completedSemesters.isEmpty || widget.currentCgpa <= 0) {
      return 8.5;
    }
    return ((widget.currentCgpa + 0.1).clamp(5.0, 10.0) * 10).round() / 10.0;
  }

  void _stepTarget(double delta) {
    HapticFeedback.selectionClick();
    setState(() {
      final next = ((_resolvedTargetCgpa() + delta) * 10).round() / 10.0;
      _targetCgpa = next.clamp(5.0, 10.0);
    });
  }

  void _stepCredits(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _nextCredits = (_nextCredits + delta).clamp(10, 30);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final hasSimCourses = widget.simCourses.isNotEmpty;
    final simSubjects = widget.simCourses
        .map((c) => SubjectGrade(
              subjectCode: c.courseCode,
              subjectName: c.courseName,
              credits: c.credits,
              grade: widget.whatIfGrades[c.courseCode] ?? 'A',
            ))
        .toList();
    final projSgpa = GpaCalculator.calculateSgpa(simSubjects);
    final projCgpa = GpaCalculator.calculateProjectedCgpa(
      completedSemesters: widget.completedSemesters,
      simulatedSubjects: simSubjects,
    );
    final projDelta = widget.completedSemesters.isEmpty
        ? null
        : (projCgpa - widget.currentCgpa);

    final targetCgpa = _resolvedTargetCgpa();
    final completedCredits = widget.completedSemesters.fold<double>(
      0.0,
      (sum, sem) => sum + (sem.totalCredits > 0 ? sem.totalCredits : 20.0),
    );
    final requiredSgpa = widget.completedSemesters.isEmpty
        ? 0.0
        : (targetCgpa * (completedCredits + _nextCredits) -
                widget.currentCgpa * completedCredits) /
            _nextCredits;

    final headerPillLabel = widget.blurred
        ? 'Hidden'
        : hasSimCourses
            ? 'Projected ${projCgpa.toStringAsFixed(2)}'
            : 'Target ${targetCgpa.toStringAsFixed(1)}';

    return CuGroupedCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _expanded = !_expanded);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'What-If & Target CGPA Studio',
                          style: CuType.rowTitle.copyWith(
                            color: CuPalette.label(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Simulate grades or calculate required SGPA',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusPill(
                    label: headerPillLabel,
                    color: CuPalette.blue(context),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: CuPalette.tertiaryLabel(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_expanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(
                          height: 0.6,
                          thickness: 0.6,
                          color: CuPalette.separator(context),
                        ),
                        const SizedBox(height: 12),
                        CuSegmentedControl<_StudioMode>(
                          segments: const [
                            (_StudioMode.simulate, 'Simulate Grades'),
                            (_StudioMode.target, 'Target CGPA'),
                          ],
                          selected: _mode,
                          onChanged: (m) => setState(() => _mode = m),
                        ),
                        const SizedBox(height: 14),
                        if (_mode == _StudioMode.simulate)
                          _buildSimulateBody(
                            context,
                            projSgpa: projSgpa,
                            projCgpa: projCgpa,
                            projDelta: projDelta,
                          )
                        else
                          _buildTargetBody(
                            context,
                            isDark: isDark,
                            targetCgpa: targetCgpa,
                            completedCredits: completedCredits,
                            requiredSgpa: requiredSgpa,
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSimulateBody(
    BuildContext context, {
    required double projSgpa,
    required double projCgpa,
    required double? projDelta,
  }) {
    if (widget.simCourses.isEmpty) {
      return Text(
        'No active credit-bearing courses synced yet — switch to Target CGPA to plan ahead.',
        style: TextStyle(
          fontSize: 13,
          color: CuPalette.secondaryLabel(context),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.blurred
                    ? 'Simulate grades below'
                    : 'SGPA ${projSgpa.toStringAsFixed(2)}  ·  CGPA ${projCgpa.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: CuPalette.label(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (!widget.blurred && projDelta != null)
              StatusPill(
                label:
                    '${projDelta >= 0 ? '+' : ''}${projDelta.toStringAsFixed(2)}',
                color: projDelta >= 0
                    ? CuPalette.green(context)
                    : CuPalette.orange(context),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Divider(height: 0.6, color: CuPalette.separator(context)),
        for (var i = 0; i < widget.simCourses.length; i++) ...[
          Builder(builder: (_) {
            final c = widget.simCourses[i];
            final current = widget.whatIfGrades[c.courseCode] ?? 'A';
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.courseName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: CuPalette.label(context),
                          ),
                        ),
                        Text(
                          '${formatCredits(c.credits)} credits',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: CuPalette.secondaryLabel(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: letterGradeColor(context, current)
                          .withValues(alpha: CuPalette.isDark(context) ? 0.2 : 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: DropdownButton<String>(
                      value: current,
                      underline: const SizedBox.shrink(),
                      isDense: true,
                      borderRadius: BorderRadius.circular(12),
                      items: GpaCalculator.orderedGrades
                          .map((g) => DropdownMenuItem(
                                value: g,
                                child: Text(
                                  g,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: letterGradeColor(context, g),
                                  ),
                                ),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          HapticFeedback.selectionClick();
                          widget.onGradeChanged(c.courseCode, v);
                        }
                      },
                    ),
                  ),
                ],
              ),
            );
          }),
          if (i < widget.simCourses.length - 1)
            Divider(height: 0.6, color: CuPalette.separator(context)),
        ],
      ],
    );
  }

  Widget _buildTargetBody(
    BuildContext context, {
    required bool isDark,
    required double targetCgpa,
    required double completedCredits,
    required double requiredSgpa,
  }) {
    final bool noResults = widget.completedSemesters.isEmpty;
    final Color calloutColor;
    final String calloutTitle;
    final String calloutSub;

    if (noResults) {
      calloutColor = CuPalette.blue(context);
      calloutTitle = 'No completed semesters yet';
      calloutSub =
          'Complete your first semester to track cumulative CGPA targets.';
    } else if (widget.blurred) {
      calloutColor = CuPalette.secondaryLabel(context);
      calloutTitle = 'Privacy mode active';
      calloutSub = 'Unhide GPA values to view required SGPA.';
    } else if (requiredSgpa <= 0) {
      calloutColor = CuPalette.green(context);
      calloutTitle = 'Already reached';
      calloutSub =
          'Current CGPA (${widget.currentCgpa.toStringAsFixed(2)}) already meets ${targetCgpa.toStringAsFixed(1)}.';
    } else if (requiredSgpa > 10.0) {
      calloutColor = CuPalette.orange(context);
      calloutTitle = 'Needs > 10.0 SGPA — spread across 2 semesters';
      calloutSub =
          'With $_nextCredits credits, reaching ${targetCgpa.toStringAsFixed(1)} exceeds the 10.0 scale.';
    } else {
      calloutColor =
          requiredSgpa <= 8.5 ? CuPalette.green(context) : CuPalette.blue(context);
      calloutTitle =
          'Need ${requiredSgpa.toStringAsFixed(2)} SGPA this semester';
      calloutSub =
          'Based on ${formatCredits(completedCredits)} completed + $_nextCredits upcoming credits.';
    }

    return Column(
      children: [
        _StepperRow(
          label: 'Target CGPA',
          value: targetCgpa.toStringAsFixed(1),
          onDecrement: targetCgpa > 5.0 ? () => _stepTarget(-0.1) : null,
          onIncrement: targetCgpa < 10.0 ? () => _stepTarget(0.1) : null,
        ),
        const SizedBox(height: 10),
        _StepperRow(
          label: 'This semester credits',
          value: '$_nextCredits cr',
          onDecrement: _nextCredits > 10 ? () => _stepCredits(-1) : null,
          onIncrement: _nextCredits < 30 ? () => _stepCredits(1) : null,
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: calloutColor.withValues(alpha: isDark ? 0.16 : 0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: calloutColor.withValues(alpha: isDark ? 0.35 : 0.22),
              width: 0.6,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                calloutTitle,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: calloutColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                calloutSub,
                style: TextStyle(
                  fontSize: 12,
                  color: CuPalette.secondaryLabel(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final String value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) {
    final fill = CuPalette.secondaryFill(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: CuPalette.label(context),
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: CuPalette.label(context),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 12),
        Container(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StepperBtn(icon: Icons.remove_rounded, onTap: onDecrement),
              Container(
                width: 0.7,
                height: 20,
                color: CuPalette.separator(context),
              ),
              _StepperBtn(icon: Icons.add_rounded, onTap: onIncrement),
            ],
          ),
        ),
      ],
    );
  }
}

class _StepperBtn extends StatelessWidget {
  const _StepperBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Icon(
            icon,
            size: 18,
            color: onTap == null
                ? CuPalette.tertiaryLabel(context)
                : CuPalette.label(context),
          ),
        ),
      );
}
