import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import 'polar_petal_chart.dart';

export 'polar_petal_chart.dart' show marksScoreColor;

/// Clean numeric formatting for assessment scores (drops trailing `.0`).
String formatMarkValue(double value) {
  final rounded = value.roundToDouble();
  if ((value - rounded).abs() < 0.05) return rounded.toInt().toString();
  return value.toStringAsFixed(1);
}

/// Unify Apple iOS 26 HIG Internal Standing cockpit featuring the
/// interactive Nightingale Polar Petal Rose Chart, floating selection detail
/// pill, info sheet, and 1-line Top / Focus callout strip.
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
  String? _selectedPetalCode;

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

  SubjectMarks? _highestSubject() {
    if (widget.marks.isEmpty) return null;
    final copy = [...widget.marks]
      ..sort((a, b) => b.percentage.compareTo(a.percentage));
    return copy.first;
  }

  SubjectMarks? _lowestSubject() {
    if (widget.marks.isEmpty) return null;
    final copy = [...widget.marks]
      ..sort((a, b) => a.percentage.compareTo(b.percentage));
    return copy.first;
  }

  SubjectMarks? _resolvedSelected() {
    if (widget.marks.isEmpty) return null;
    if (_selectedPetalCode != null) {
      final hit = widget.marks
          .where((m) => m.subjectCode == _selectedPetalCode)
          .firstOrNull;
      if (hit != null) return hit;
    }
    return _highestSubject();
  }

  void _showInfoDialog(BuildContext context) {
    HapticFeedback.selectionClick();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Internal Standing'),
        content: const Text(
          'Weighted average across all graded internal assessments. Dashed ring marks the 80% target.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  String _humanSessionLabel(String raw) {
    final clean = raw.trim();
    if (clean.isEmpty) return '';
    // Suppress raw internal numeric session codes such as "Session 26271" or "26271".
    if (RegExp(r'^(?:session\s*)?\d{4,}$', caseSensitive: false).hasMatch(clean)) {
      return '';
    }
    return clean;
  }

  @override
  Widget build(BuildContext context) {
    final avgPct = _computeWeightedAverage();
    final totalAssessments =
        widget.marks.fold<int>(0, (sum, m) => sum + m.components.length);
    final isDark = CuPalette.isDark(context);
    final highest = _highestSubject();
    final lowest = _lowestSubject();
    final selected = _resolvedSelected();
    final sessionLabel = _humanSessionLabel(widget.sessionLabel);
    final heroColor = widget.blurred
        ? CuPalette.label(context)
        : marksScoreColor(context, avgPct);

    return CuGroupedCard(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Header Row: Kicker + Info icon
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'INTERNAL STANDING',
                    style: CuType.kicker.copyWith(
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => _showInfoDialog(context),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),

          // Metric Row: Bold tabular weighted avg + session pill / subjects · exams
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  widget.blurred ? '•••%' : '${avgPct.toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.7,
                    height: 1.05,
                    color: heroColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sessionLabel.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: CuPalette.secondaryFill(context)
                                .withValues(alpha: isDark ? 0.85 : 0.72),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            sessionLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      if (sessionLabel.isNotEmpty)
                        const SizedBox(height: 3),
                      Text(
                        '${widget.marks.length} Subject${widget.marks.length == 1 ? '' : 's'} · $totalAssessments Assessment${totalAssessments == 1 ? '' : 's'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: CuPalette.secondaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Divider(
              height: 0.6,
              thickness: 0.6,
              color: CuPalette.separator(context),
            ),
          ),
          const SizedBox(height: 10),

          // Nightingale Polar Petal Rose Chart (minimal side padding for crisp 360dp labels)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: PolarPetalChart(
              marks: widget.marks,
              averagePercentage: avgPct,
              selectedSubjectCode: selected?.subjectCode,
              topSubjectCode: highest?.subjectCode,
              blurred: widget.blurred,
              onSelectPetal: (code) => setState(() => _selectedPetalCode = code),
            ),
          ),

          // Non-overlapping dashed target ring legend cleanly below the chart
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 18,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (var i = 0; i < 3; i++)
                        Container(
                          width: 4.5,
                          height: 1.5,
                          decoration: BoxDecoration(
                            color: CuPalette.secondaryLabel(context)
                                .withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '80% Target',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),

          // Floating Selection Detail Pill
          if (selected != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: _SelectionDetailPill(
                marks: selected,
                blurred: widget.blurred,
                onView: () {
                  HapticFeedback.selectionClick();
                  widget.onSelectSubject(selected.subjectCode);
                },
              ),
            ),
          ],

          // 1-Line Smart Callout Strip
          if (highest != null && lowest != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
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
            ),
          ],
        ],
      ),
    );
  }
}

class _SelectionDetailPill extends StatelessWidget {
  const _SelectionDetailPill({
    required this.marks,
    required this.blurred,
    required this.onView,
  });

  final SubjectMarks marks;
  final bool blurred;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final pillBg = isDark ? CuPalette.darkSecondaryFill : Colors.white;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.07);
    final accent = blurred
        ? CuPalette.secondaryLabel(context)
        : marksScoreColor(context, marks.percentage);
    final examCount = marks.components.length;

    return Container(
      decoration: BoxDecoration(
        color: pillBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor, width: 0.5),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x14000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onView,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 13.5,
                        color: CuPalette.secondaryLabel(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      children: [
                        TextSpan(
                          text: marks.subjectName,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: CuPalette.label(context),
                          ),
                        ),
                        TextSpan(
                          text: blurred
                              ? ' · ••% · $examCount assessment${examCount == 1 ? '' : 's'}'
                              : ' · ${marks.percentage.toStringAsFixed(1)}% · $examCount assessment${examCount == 1 ? '' : 's'}',
                        ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'View',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: CuPalette.blue(context),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 17,
                      color: CuPalette.blue(context),
                    ),
                  ],
                ),
              ],
            ),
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
