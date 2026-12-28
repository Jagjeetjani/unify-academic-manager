import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';

/// Calibrated academic marks semantic color bands (distinct from 75% attendance).
/// - `>= 80%`: Apple System Green
/// - `65% – 79.9%`: Apple System Blue
/// - `50% – 64.9%`: Apple System Orange
/// - `< 50%`: Apple System Red
Color marksScoreColor(BuildContext context, double pct) {
  if (pct >= 80.0) return CuPalette.green(context);
  if (pct >= 65.0) return CuPalette.blue(context);
  if (pct >= 50.0) return CuPalette.orange(context);
  return CuPalette.red(context);
}

/// Clean numeric formatting for assessment scores (drops trailing `.0`).
String formatMarkValue(double value) {
  final rounded = value.roundToDouble();
  if ((value - rounded).abs() < 0.05) return rounded.toInt().toString();
  return value.toStringAsFixed(1);
}

enum MarksSortOrder { highest, needsFocus }

/// Original CU Pulse Apple iOS 26 HIG Marks Cockpit:
/// - Weighted internal standing hero + session pill
/// - Apple Storage-style proportional score distribution bar
/// - Full-subject-name ranked benchmark bars with vertical 80% benchmark tick
/// - Smart viewport cap (top 5 + inline toggle for 6+ subjects)
/// - 1-line Top / Focus callout strip
class InternalStandingCard extends StatefulWidget {
  const InternalStandingCard({
    super.key,
    required this.marks,
    required this.sessionLabel,
    required this.blurred,
    required this.onSelectSubject,
    this.highlightedSubjectCode,
  });

  final List<SubjectMarks> marks;
  final String sessionLabel;
  final bool blurred;
  final ValueChanged<String> onSelectSubject;
  final String? highlightedSubjectCode;

  @override
  State<InternalStandingCard> createState() => _InternalStandingCardState();
}

class _InternalStandingCardState extends State<InternalStandingCard> {
  static const int _initialCap = 5;

  MarksSortOrder _sortOrder = MarksSortOrder.highest;
  bool _showAll = false;

  double _computeWeightedAverage() {
    var totalObt = 0.0;
    var totalMax = 0.0;
    for (final m in widget.marks) {
      totalObt += m.totalObtained;
      totalMax += m.totalMax;
    }
    if (totalMax <= 0) return 0.0;
    return (totalObt / totalMax) * 100.0;
  }

  List<SubjectMarks> _sortedMarks() {
    final copy = [...widget.marks];
    copy.sort((a, b) {
      final cmp = a.percentage.compareTo(b.percentage);
      if (cmp != 0) {
        return _sortOrder == MarksSortOrder.highest ? -cmp : cmp;
      }
      return a.subjectName.toLowerCase().compareTo(b.subjectName.toLowerCase());
    });
    return copy;
  }

  @override
  Widget build(BuildContext context) {
    final avgPct = _computeWeightedAverage();
    final isDark = CuPalette.isDark(context);
    final green = CuPalette.green(context);
    final blue = CuPalette.blue(context);
    final orange = CuPalette.orange(context);
    final red = CuPalette.red(context);

    final strongCount = widget.marks.where((m) => m.percentage >= 80.0).length;
    final steadyCount = widget.marks
        .where((m) => m.percentage >= 65.0 && m.percentage < 80.0)
        .length;
    final focusSubjects =
        widget.marks.where((m) => m.percentage < 65.0).toList();
    final focusCount = focusSubjects.length;
    final hasCriticalFocus = focusSubjects.any((m) => m.percentage < 50.0);
    final focusColor = hasCriticalFocus ? red : orange;

    final sorted = _sortedMarks();
    final canToggleCap = sorted.length > _initialCap;
    final visible =
        (_showAll || !canToggleCap) ? sorted : sorted.take(_initialCap).toList();

    final ascending = [...widget.marks]
      ..sort((a, b) => a.percentage.compareTo(b.percentage));
    final lowest = ascending.firstOrNull;
    final highest = ascending.lastOrNull;

    final heroColor =
        widget.blurred ? CuPalette.secondaryLabel(context) : marksScoreColor(context, avgPct);

    return CuGroupedCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hero header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'INTERNAL STANDING',
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          widget.blurred
                              ? '•••%'
                              : '${avgPct.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.7,
                            height: 1.05,
                            color: widget.blurred
                                ? CuPalette.label(context)
                                : heroColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'weighted avg',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.sessionLabel.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: CuPalette.secondaryFill(context)
                        .withValues(alpha: isDark ? 0.85 : 0.72),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    widget.sessionLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),

          // Apple Storage-style proportional distribution bar
          _DistributionBar(
            strongCount: strongCount,
            steadyCount: steadyCount,
            focusCount: focusCount,
            strongColor: green,
            steadyColor: blue,
            focusColor: focusColor,
            blurred: widget.blurred,
          ),
          const SizedBox(height: 8),
          _DistributionLegend(
            strongCount: strongCount,
            steadyCount: steadyCount,
            focusCount: focusCount,
            strongColor: green,
            steadyColor: blue,
            focusColor: focusColor,
            blurred: widget.blurred,
          ),
          const SizedBox(height: 16),

          Divider(
            height: 0.6,
            thickness: 0.6,
            color: CuPalette.separator(context),
          ),
          const SizedBox(height: 12),

          // Ranked Benchmark Chart Header
          Row(
            children: [
              Expanded(
                child: Text(
                  'Ranked Subjects',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: CuPalette.label(context),
                  ),
                ),
              ),
              Material(
                color: CuPalette.secondaryFill(context)
                    .withValues(alpha: isDark ? 0.8 : 0.65),
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _sortOrder = _sortOrder == MarksSortOrder.highest
                          ? MarksSortOrder.needsFocus
                          : MarksSortOrder.highest;
                    });
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _sortOrder == MarksSortOrder.highest
                              ? 'Highest ↓'
                              : 'Needs Focus ↑',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.label(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Full-Subject-Name Ranked Rows
          for (var i = 0; i < visible.length; i++) ...[
            _RankedSubjectRow(
              marks: visible[i],
              blurred: widget.blurred,
              isHighlighted:
                  widget.highlightedSubjectCode == visible[i].subjectCode,
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onSelectSubject(visible[i].subjectCode);
              },
            ),
            if (i < visible.length - 1) const SizedBox(height: 6),
          ],

          if (canToggleCap) ...[
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  foregroundColor: CuPalette.blue(context),
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() => _showAll = !_showAll);
                },
                child: Text(
                  _showAll
                      ? 'Show top $_initialCap'
                      : 'Show all ${sorted.length} subjects',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],

          // Smart 1-line callout strip
          if (highest != null && lowest != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: CuPalette.secondaryFill(context)
                    .withValues(alpha: isDark ? 0.48 : 0.42),
                borderRadius: BorderRadius.circular(10),
              ),
              child: widget.blurred
                  ? Text(
                      'Privacy mode active — scores hidden',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: CuPalette.secondaryLabel(context),
                      ),
                    )
                  : _SmartCalloutText(highest: highest, lowest: lowest),
            ),
          ],
        ],
      ),
    );
  }
}

class _DistributionBar extends StatelessWidget {
  const _DistributionBar({
    required this.strongCount,
    required this.steadyCount,
    required this.focusCount,
    required this.strongColor,
    required this.steadyColor,
    required this.focusColor,
    required this.blurred,
  });

  final int strongCount;
  final int steadyCount;
  final int focusCount;
  final Color strongColor;
  final Color steadyColor;
  final Color focusColor;
  final bool blurred;

  @override
  Widget build(BuildContext context) {
    final total = strongCount + steadyCount + focusCount;
    if (blurred || total <= 0) {
      return Container(
        height: 8,
        width: double.infinity,
        decoration: BoxDecoration(
          color: CuPalette.secondaryFill(context),
          borderRadius: BorderRadius.circular(999),
        ),
      );
    }

    final segments = <(int count, Color color)>[
      if (strongCount > 0) (strongCount, strongColor),
      if (steadyCount > 0) (steadyCount, steadyColor),
      if (focusCount > 0) (focusCount, focusColor),
    ];

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 8,
        child: Row(
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              Expanded(
                flex: segments[i].$1,
                child: Container(color: segments[i].$2),
              ),
              if (i < segments.length - 1)
                Container(width: 2, color: CuPalette.cardBg(context)),
            ],
          ],
        ),
      ),
    );
  }
}

class _DistributionLegend extends StatelessWidget {
  const _DistributionLegend({
    required this.strongCount,
    required this.steadyCount,
    required this.focusCount,
    required this.strongColor,
    required this.steadyColor,
    required this.focusColor,
    required this.blurred,
  });

  final int strongCount;
  final int steadyCount;
  final int focusCount;
  final Color strongColor;
  final Color steadyColor;
  final Color focusColor;
  final bool blurred;

  @override
  Widget build(BuildContext context) {
    if (blurred) {
      return Text(
        'Distribution hidden',
        style: TextStyle(
          fontSize: 12,
          color: CuPalette.secondaryLabel(context),
        ),
      );
    }

    final items = <(String label, Color color)>[
      if (strongCount > 0) ('$strongCount Strong', strongColor),
      if (steadyCount > 0) ('$steadyCount Steady', steadyColor),
      if (focusCount > 0) ('$focusCount Focus', focusColor),
    ];

    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: items[i].$2,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                items[i].$1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: CuPalette.secondaryLabel(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _RankedSubjectRow extends StatelessWidget {
  const _RankedSubjectRow({
    required this.marks,
    required this.blurred,
    required this.isHighlighted,
    required this.onTap,
  });

  final SubjectMarks marks;
  final bool blurred;
  final bool isHighlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pct = marks.percentage.clamp(0.0, 100.0);
    final isDark = CuPalette.isDark(context);
    final barColor = blurred
        ? CuPalette.secondaryFill(context)
        : marksScoreColor(context, pct);
    final labelColor = blurred
        ? CuPalette.secondaryLabel(context)
        : marksScoreColor(context, pct);
    final tickColor = isDark
        ? Colors.white.withValues(alpha: 0.45)
        : Colors.black.withValues(alpha: 0.28);

    return Material(
      color: isHighlighted
          ? barColor.withValues(alpha: isDark ? 0.14 : 0.08)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      marks.subjectName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.15,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    blurred ? '••%' : '${marks.percentage.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: labelColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.0, end: blurred ? 0.0 : pct / 100.0),
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutCubic,
                builder: (_, animValue, __) => LayoutBuilder(
                  builder: (_, constraints) {
                    final maxW = constraints.maxWidth;
                    final tickLeft = (maxW * 0.80 - 0.6).clamp(0.0, maxW);
                    return SizedBox(
                      height: 10,
                      width: maxW,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(
                            height: 6,
                            width: maxW,
                            decoration: BoxDecoration(
                              color: CuPalette.secondaryFill(context),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          Container(
                            height: 6,
                            width: maxW * animValue.clamp(0.0, 1.0),
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          // Subtle vertical 80% benchmark tick
                          Positioned(
                            left: tickLeft,
                            top: 0,
                            bottom: 0,
                            child: Container(
                              width: 1.4,
                              decoration: BoxDecoration(
                                color: tickColor,
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmartCalloutText extends StatelessWidget {
  const _SmartCalloutText({
    required this.highest,
    required this.lowest,
  });

  final SubjectMarks highest;
  final SubjectMarks lowest;

  @override
  Widget build(BuildContext context) {
    final secondary = CuPalette.secondaryLabel(context);
    final primary = CuPalette.label(context);
    final isSingle = highest.subjectCode == lowest.subjectCode;
    final topPct = highest.percentage.round();
    final lowPct = lowest.percentage.round();

    final styleBase = TextStyle(
      fontSize: 12,
      color: secondary,
      height: 1.3,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    if (isSingle) {
      return Text.rich(
        TextSpan(
          style: styleBase,
          children: [
            const TextSpan(text: 'Leading: '),
            TextSpan(
              text: '${highest.subjectName} ($topPct%)',
              style: TextStyle(fontWeight: FontWeight.w600, color: primary),
            ),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }

    return Text.rich(
      TextSpan(
        style: styleBase,
        children: [
          const TextSpan(text: 'Top: '),
          TextSpan(
            text: '${highest.subjectName} ($topPct%)',
            style: TextStyle(fontWeight: FontWeight.w600, color: primary),
          ),
          const TextSpan(text: '  ·  Focus: '),
          TextSpan(
            text: '${lowest.subjectName} ($lowPct%)',
            style: TextStyle(fontWeight: FontWeight.w600, color: primary),
          ),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
