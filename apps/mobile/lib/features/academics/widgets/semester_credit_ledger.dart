import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/widgets/unify_motion.dart';

/// Compact numeric credit formatter (drops trailing `.0`).
String formatCredits(double credits) {
  final rounded = credits.roundToDouble();
  if ((credits - rounded).abs() < 0.05) return rounded.toInt().toString();
  return credits.toStringAsFixed(1);
}

/// Compact marks formatter (keeps up to 2 decimals, drops trailing zeros).
String formatResultMark(double value) {
  final rounded = value.roundToDouble();
  if ((value - rounded).abs() < 0.005) return rounded.toInt().toString();
  var text = value.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

/// Detects qualifying / pass-only non-GPA courses so CUIMS rows such as
/// `QUALIFIED` never wrap awkwardly or display `0 pts`.
bool isQualifyingGrade(String rawGrade) {
  final g = rawGrade.trim().toUpperCase();
  if (g.isEmpty) return false;
  return g == 'QUALIFIED' ||
      g == 'QUAL' ||
      g.startsWith('QUAL') ||
      g == 'PASS' ||
      g == 'Q' ||
      g == 'S' ||
      g == 'SATISFACTORY';
}

bool isQualifyingCourse(SubjectGrade subject) =>
    isQualifyingGrade(subject.grade);

/// Calibrated Apple HIG credit-weight & grade-band colors across Light, Dark & AMOLED.
Color creditBandColor(BuildContext context, String rawGrade) {
  final isDark = CuPalette.isDark(context);
  final g = rawGrade.trim().toUpperCase();
  if (isQualifyingGrade(g)) {
    return isDark ? const Color(0xFF636366) : const Color(0xFF8E8E93);
  }
  return switch (g) {
    'O' || 'A+' => isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
    'A' || 'A-' => CuPalette.green(context),
    'B+' => isDark ? const Color(0xFF64D2FF) : const Color(0xFF32ADE6),
    'B' || 'B-' => CuPalette.blue(context),
    'C+' || 'C' || 'C-' || 'D+' || 'D' || 'E' || 'P' =>
      CuPalette.orange(context),
    'F' || 'I' || 'AB' => CuPalette.red(context),
    _ => isDark ? const Color(0xFF636366) : const Color(0xFF8E8E93),
  };
}

enum _LedgerSortMode { impact, grade }

enum _GradeBandKey { top, a, bPlus, b, mid, fail, pass }

class _CreditBandSummary {
  const _CreditBandSummary({
    required this.key,
    required this.label,
    required this.credits,
    required this.color,
  });

  final _GradeBandKey key;
  final String label;
  final double credits;
  final Color color;
}

_GradeBandKey _bandForGrade(String rawGrade) {
  final g = rawGrade.trim().toUpperCase();
  if (isQualifyingGrade(g)) return _GradeBandKey.pass;
  return switch (g) {
    'O' || 'A+' => _GradeBandKey.top,
    'A' || 'A-' => _GradeBandKey.a,
    'B+' => _GradeBandKey.bPlus,
    'B' || 'B-' => _GradeBandKey.b,
    'C+' || 'C' || 'C-' || 'D+' || 'D' || 'E' || 'P' => _GradeBandKey.mid,
    'F' || 'I' || 'AB' => _GradeBandKey.fail,
    _ => _GradeBandKey.pass,
  };
}

/// Relative sort rank for grade ordering so `C+` sits cleanly between `B` and `C`
/// without altering `GpaCalculator.defaultCuScale`.
double _gradeSortRank(SubjectGrade sg) {
  final g = sg.grade.trim().toUpperCase();
  const ranks = <String, double>{
    'O': 100,
    'A+': 90,
    'A': 80,
    'A-': 77,
    'B+': 70,
    'B': 60,
    'B-': 57,
    'C+': 55,
    'C': 50,
    'C-': 47,
    'D+': 45,
    'D': 40,
    'P': 40,
    'E': 30,
    'F': 0,
    'I': 0,
    'AB': 0,
  };
  final explicit = ranks[g];
  if (explicit != null) return explicit;
  if (sg.gradePoints != null) return sg.gradePoints! * 10.0;
  return GpaCalculator.pointsForGrade(g) * 10.0;
}

String _semesterKicker(String rawSemester) {
  final s = rawSemester.trim();
  if (s.isEmpty) return 'SEMESTER';
  final numMatch = RegExp(r'^sem(?:ester)?\.?\s*(\d+)$', caseSensitive: false)
      .firstMatch(s);
  if (numMatch != null) return 'SEMESTER ${numMatch.group(1)}';
  if (RegExp(r'^\d+$').hasMatch(s)) return 'SEMESTER $s';
  return s.toUpperCase();
}

/// Hybrid Results tab showcase:
/// - Option 1: Rounded credit-weight horizontal distribution bar + dot legend
/// - Option 3: Clean credit-share ledger (zero left square badges, grade-only
///   or `Pass` right-side pill)
class SemesterCreditLedger extends StatefulWidget {
  const SemesterCreditLedger({
    super.key,
    required this.semester,
    required this.blurred,
    this.sessionBadge,
    this.isEstimatedSgpa = false,
    this.hasSgpa = true,
  });

  final SemesterResult semester;
  final bool blurred;
  final String? sessionBadge;
  final bool isEstimatedSgpa;
  final bool hasSgpa;

  @override
  State<SemesterCreditLedger> createState() => _SemesterCreditLedgerState();
}

class _SemesterCreditLedgerState extends State<SemesterCreditLedger> {
  _LedgerSortMode _sortMode = _LedgerSortMode.impact;

  List<SubjectGrade> _sortedSubjects() {
    final copy = [...widget.semester.subjects];
    copy.sort((a, b) {
      final aQual = isQualifyingCourse(a);
      final bQual = isQualifyingCourse(b);
      if (_sortMode == _LedgerSortMode.impact) {
        final crCmp = b.credits.compareTo(a.credits);
        if (crCmp != 0) return crCmp;
        if (aQual != bQual) return aQual ? 1 : -1;
        final rkCmp = _gradeSortRank(b).compareTo(_gradeSortRank(a));
        if (rkCmp != 0) return rkCmp;
        return a.subjectName.toLowerCase().compareTo(b.subjectName.toLowerCase());
      } else {
        if (aQual != bQual) return aQual ? 1 : -1;
        final rkCmp = _gradeSortRank(b).compareTo(_gradeSortRank(a));
        if (rkCmp != 0) return rkCmp;
        final crCmp = b.credits.compareTo(a.credits);
        if (crCmp != 0) return crCmp;
        return a.subjectName.toLowerCase().compareTo(b.subjectName.toLowerCase());
      }
    });
    return copy;
  }

  List<_CreditBandSummary> _buildCreditBands(BuildContext context) {
    final creditsByBand = <_GradeBandKey, double>{};
    final gradesByBand = <_GradeBandKey, Set<String>>{};

    for (final sg in widget.semester.subjects) {
      final cr = sg.credits > 0 ? sg.credits : 0.0;
      if (cr <= 0) continue;
      final key = _bandForGrade(sg.grade);
      creditsByBand[key] = (creditsByBand[key] ?? 0.0) + cr;
      gradesByBand.putIfAbsent(key, () => <String>{}).add(
            isQualifyingCourse(sg) ? 'Pass' : sg.grade.trim().toUpperCase(),
          );
    }

    String labelFor(_GradeBandKey key, Set<String> grades) {
      if (key == _GradeBandKey.pass) return 'Pass';
      if (grades.length == 1) return grades.first;
      return switch (key) {
        _GradeBandKey.top => 'O/A+',
        _GradeBandKey.a => 'A',
        _GradeBandKey.bPlus => 'B+',
        _GradeBandKey.b => 'B',
        _GradeBandKey.mid =>
          grades.length == 2 ? grades.join('/') : 'C–P',
        _GradeBandKey.fail => 'F',
        _GradeBandKey.pass => 'Pass',
      };
    }

    Color colorFor(_GradeBandKey key) => switch (key) {
          _GradeBandKey.top => creditBandColor(context, 'O'),
          _GradeBandKey.a => creditBandColor(context, 'A'),
          _GradeBandKey.bPlus => creditBandColor(context, 'B+'),
          _GradeBandKey.b => creditBandColor(context, 'B'),
          _GradeBandKey.mid => creditBandColor(context, 'C'),
          _GradeBandKey.fail => creditBandColor(context, 'F'),
          _GradeBandKey.pass => creditBandColor(context, 'PASS'),
        };

    final out = <_CreditBandSummary>[];
    for (final key in _GradeBandKey.values) {
      final cr = creditsByBand[key] ?? 0.0;
      if (cr <= 0) continue;
      out.add(_CreditBandSummary(
        key: key,
        label: labelFor(key, gradesByBand[key] ?? const {}),
        credits: cr,
        color: colorFor(key),
      ));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final sem = widget.semester;
    final totalCr = sem.totalCredits;
    final subCount = sem.subjects.length;
    final creditWord = (totalCr - 1.0).abs() < 0.05 ? 'Credit' : 'Credits';
    final subjectWord = subCount == 1 ? 'Subject' : 'Subjects';
    final bands = _buildCreditBands(context);
    final sorted = _sortedSubjects();
    final isDark = CuPalette.isDark(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Semester Summary Card (Option 3 header + Option 1 pill credit bar)
        CuGroupedCard(
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _semesterKicker(sem.semester),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                  if (widget.sessionBadge != null &&
                      widget.sessionBadge!.trim().isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: StatusPill(
                        label: widget.sessionBadge!.trim(),
                        color: widget.sessionBadge!
                                .toLowerCase()
                                .startsWith('session')
                            ? CuPalette.blue(context)
                            : CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  widget.blurred
                      ? Text(
                          widget.isEstimatedSgpa ? 'Est. SGPA •••' : 'SGPA •••',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            color: CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        )
                      : !widget.hasSgpa
                          ? Text(
                              'SGPA —',
                              style: TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.5,
                                color: CuPalette.label(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            )
                          : CuAnimatedNumber(
                              value: sem.sgpa,
                              builder: (_, v) => Text(
                                '${widget.isEstimatedSgpa ? 'Est. SGPA' : 'SGPA'} ${v.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.5,
                                  color: CuPalette.label(context),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                  if (widget.isEstimatedSgpa && !widget.blurred)
                    StatusPill(
                      label: 'Estimated',
                      color: CuPalette.orange(context),
                    ),
                  Text(
                    '${formatCredits(totalCr)} $creditWord · $subCount $subjectWord',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              if (bands.isNotEmpty) ...[
                const SizedBox(height: 13),
                _CreditWeightBar(
                  key: ValueKey(
                    '${sem.semester}_${sem.subjects.length}_${widget.blurred}',
                  ),
                  bands: bands,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    for (final b in bands)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7.5,
                            height: 7.5,
                            decoration: BoxDecoration(
                              color: b.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${b.label} · ${formatCredits(b.credits)} cr',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: Material(
                  color: CuPalette.secondaryFill(context)
                      .withValues(alpha: isDark ? 0.85 : 0.72),
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _sortMode = _sortMode == _LedgerSortMode.impact
                            ? _LedgerSortMode.grade
                            : _LedgerSortMode.impact;
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      child: Text(
                        _sortMode == _LedgerSortMode.impact
                            ? 'Sort: Impact ↓'
                            : 'Sort: Grade ↓',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: CuPalette.label(context),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Credit-Share Ledger Card (zero left square badges)
        if (sorted.isEmpty)
          CuGroupedCard(
            child: Text(
              'No subject grade entries recorded for ${sem.semester}.',
              style: TextStyle(
                fontSize: 13.5,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
          )
        else
          CuInsetGroupedList(
            dividerIndent: 16,
            children: [
              for (final sg in sorted)
                CreditLedgerRow(
                  subject: sg,
                  blurred: widget.blurred,
                ),
            ],
          ),
      ],
    );
  }
}

class _CreditWeightBar extends StatelessWidget {
  const _CreditWeightBar({super.key, required this.bands});
  final List<_CreditBandSummary> bands;

  @override
  Widget build(BuildContext context) {
    final totalFlex = bands.fold<double>(0.0, (s, b) => s + b.credits);
    if (totalFlex <= 0) return const SizedBox.shrink();
    final trackColor = CuPalette.secondaryFill(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 10,
        width: double.infinity,
        color: trackColor,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          builder: (_, t, child) => Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: t.clamp(0.0, 1.0),
              child: child,
            ),
          ),
          child: Row(
            children: [
              for (var i = 0; i < bands.length; i++) ...[
                Expanded(
                  flex: (bands[i].credits * 100).round().clamp(1, 10000),
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(
                      color: bands[i].color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                if (i < bands.length - 1) const SizedBox(width: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class CreditLedgerRow extends StatelessWidget {
  const CreditLedgerRow({
    super.key,
    required this.subject,
    required this.blurred,
  });

  final SubjectGrade subject;
  final bool blurred;

  String? _marksLine() {
    final hasInt = subject.internalMarks != null;
    final hasExt = subject.externalMarks != null;
    if (!hasInt && !hasExt) return null;
    if (blurred) {
      return [
        if (hasInt) 'Int: ••',
        if (hasExt) 'Ext: ••',
      ].join(' · ');
    }
    return [
      if (hasInt) 'Int: ${formatResultMark(subject.internalMarks!)}',
      if (hasExt) 'Ext: ${formatResultMark(subject.externalMarks!)}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final qualifying = isQualifyingCourse(subject);
    final rawGrade = subject.grade.trim().toUpperCase();
    final bandColor = creditBandColor(context, rawGrade);
    final pillColor = blurred ? CuPalette.secondaryLabel(context) : bandColor;
    final code = subject.subjectCode.trim();
    final metaLabel = code.isEmpty
        ? '${formatCredits(subject.credits)} cr'
        : '$code · ${formatCredits(subject.credits)} cr';
    final marksLine = _marksLine();

    final String pillText;
    if (qualifying) {
      pillText = 'Pass';
    } else if (blurred) {
      pillText = '••';
    } else {
      pillText = rawGrade;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subject.subjectName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: CuType.rowTitle.copyWith(
                    color: CuPalette.label(context),
                    height: 1.24,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: bandColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        metaLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: CuPalette.secondaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                if (marksLine != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    marksLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: CuPalette.tertiaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            constraints: const BoxConstraints(minWidth: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: pillColor.withValues(alpha: isDark ? 0.20 : 0.13),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              pillText,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: pillColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
