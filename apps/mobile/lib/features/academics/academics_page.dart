import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';
import 'widgets/gpa_studio_card.dart';
import 'widgets/internal_standing_card.dart';

enum _AcademicsTab { marks, results }

class AcademicsPage extends ConsumerStatefulWidget {
  const AcademicsPage({super.key});

  @override
  ConsumerState<AcademicsPage> createState() => _AcademicsPageState();
}

class _AcademicsPageState extends ConsumerState<AcademicsPage> {
  final Map<String, String> _whatIfGrades = {};
  final Set<String> _expandedSubjectCodes = {};
  final Map<String, GlobalKey> _subjectCardKeys = {};
  String? _highlightedSubjectCode;
  int? _selectedSemesterIndex;
  _AcademicsTab _tab = _AcademicsTab.marks;

  GlobalKey _keyForSubject(String code) =>
      _subjectCardKeys.putIfAbsent(code, () => GlobalKey());

  void _toggleSubject(String code) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_expandedSubjectCodes.remove(code)) {
        _expandedSubjectCodes.add(code);
      }
    });
  }

  void _focusSubjectCard(String code) {
    setState(() {
      _expandedSubjectCodes.add(code);
      _highlightedSubjectCode = code;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _subjectCardKeys[code]?.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: 0.15,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final ctrl = ref.read(appControllerProvider.notifier);
      await ctrl.ensureSectionLoaded('results');
      if (!mounted) return;
      await ctrl.ensureSectionLoaded('marks');
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(
        icon: Icons.school_outlined,
        title: 'No marks or results yet',
        subtitle: 'Sync with CUIMS to inspect internal marks & CGPA.',
      );
    }

    final hideCgpa = state.preferences.hideCgpa;
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Academics',
                    style: CuType.largeTitle.copyWith(
                      color: CuPalette.label(context),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: hideCgpa ? 'Show CGPA' : 'Hide CGPA (Privacy)',
                  onPressed: () =>
                      ref.read(appControllerProvider.notifier).updatePreferences(
                            state.preferences.copyWith(hideCgpa: !hideCgpa),
                          ),
                  icon: Icon(
                    hideCgpa
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: CuPalette.blue(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            CuSegmentedControl<_AcademicsTab>(
              segments: const [
                (_AcademicsTab.marks, 'Marks'),
                (_AcademicsTab.results, 'Results & GPA'),
              ],
              selected: _tab,
              onChanged: (v) => setState(() => _tab = v),
            ),
            const SizedBox(height: 14),
            if (_tab == _AcademicsTab.marks)
              ..._buildMarksSections(
                snap.marks,
                hideCgpa,
                state.syncWarnings,
              )
            else
              ..._buildResultsSections(snap, hideCgpa, state.syncWarnings),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildMarksSections(
    List<SubjectMarks> marks,
    bool blurred,
    List<String> warnings,
  ) {
    final marksWarn = warnings
        .where((w) => w.toLowerCase().contains('marks'))
        .firstOrNull;
    if (marks.isEmpty) {
      return [
        const SizedBox(height: 60),
        EmptyHint(
          icon: Icons.assessment_outlined,
          title: 'No marks loaded yet',
          subtitle: marksWarn ??
              'Pull to refresh or tap below to fetch internal MST, quiz & assignment marks.',
          action: OutlinedButton.icon(
            onPressed: () => ref
                .read(appControllerProvider.notifier)
                .refreshMarksAndResults(),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh'),
          ),
        ),
      ];
    }

    final activeSessionRaw = marks
        .map((m) => m.semester.trim())
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final activeSession = activeSessionRaw.isEmpty
        ? ''
        : (RegExp(r'^\d+$').hasMatch(activeSessionRaw)
            ? 'Sem $activeSessionRaw'
            : activeSessionRaw);
    final allExpanded = marks.isNotEmpty &&
        marks.every((m) => _expandedSubjectCodes.contains(m.subjectCode));

    return [
      InternalStandingCard(
        marks: marks,
        sessionLabel: activeSession,
        blurred: blurred,
        highlightedSubjectCode: _highlightedSubjectCode,
        onSelectSubject: _focusSubjectCard,
      ),
      CuSectionHeader(
        title: 'Subject Breakdown',
        padding: const EdgeInsets.fromLTRB(4, 18, 0, 4),
        trailing: TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            foregroundColor: CuPalette.blue(context),
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            setState(() {
              if (allExpanded) {
                _expandedSubjectCodes.clear();
              } else {
                _expandedSubjectCodes
                    .addAll(marks.map((m) => m.subjectCode));
              }
            });
          },
          child: Text(
            allExpanded ? 'Collapse All' : 'Expand All',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      CuInsetGroupedList(
        dividerIndent: 16,
        children: [
          for (final m in marks)
            _MarksAccordionRow(
              key: _keyForSubject(m.subjectCode),
              marks: m,
              blurred: blurred,
              isExpanded: _expandedSubjectCodes.contains(m.subjectCode),
              isHighlighted: _highlightedSubjectCode == m.subjectCode,
              onToggle: () => _toggleSubject(m.subjectCode),
            ),
        ],
      ),
    ];
  }

  List<Widget> _buildResultsSections(
    AcademicSnapshot snap,
    bool blurred,
    List<String> warnings,
  ) {
    final results = snap.results;
    final resWarn = warnings
        .where((w) => w.toLowerCase().contains('result'))
        .firstOrNull;
    final simCourses = snap.courses.where((c) => c.credits > 0).toList();
    if (results.isEmpty && simCourses.isEmpty) {
      return [
        const SizedBox(height: 60),
        EmptyHint(
          icon: Icons.school_outlined,
          title: 'No results loaded yet',
          subtitle: resWarn ??
              'Pull to refresh or tap below to sync semester grades & CGPA.',
          action: OutlinedButton.icon(
            onPressed: () => ref
                .read(appControllerProvider.notifier)
                .refreshMarksAndResults(),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh'),
          ),
        ),
      ];
    }

    final delta = results.length >= 2
        ? results.last.cgpa - results[results.length - 2].cgpa
        : null;
    final activeIdx = results.isEmpty
        ? -1
        : (_selectedSemesterIndex ?? (results.length - 1))
            .clamp(0, results.length - 1);
    final activeSem = activeIdx >= 0 ? results[activeIdx] : null;
    final gradeProfile =
        activeSem == null ? const <(String, int)>[] : _buildGradeProfile(activeSem.subjects);
    final isDark = CuPalette.isDark(context);

    return [
      // Dual-Line CGPA & SGPA Trajectory Card
      CuGroupedCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CGPA',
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
                          blurred
                              ? '•.••'
                              : (results.isEmpty
                                  ? '—'
                                  : snap.latestCgpa.toStringAsFixed(2)),
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.7,
                            height: 1.05,
                            color: CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '/ 10',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: CuPalette.secondaryLabel(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const Spacer(),
                if (!blurred && delta != null)
                  StatusPill(
                    label:
                        '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(2)}',
                    color: delta >= 0
                        ? CuPalette.green(context)
                        : CuPalette.orange(context),
                  )
                else if (!blurred && results.isNotEmpty)
                  StatusPill(
                    label:
                        '${results.length} Semester${results.length == 1 ? '' : 's'}',
                    color: CuPalette.blue(context),
                  ),
              ],
            ),
            if (results.length >= 2 && !blurred) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  _LegendDot(label: 'SGPA', color: CuPalette.blue(context)),
                  const SizedBox(width: 14),
                  _LegendDot(label: 'CGPA', color: CuPalette.pink(context)),
                  const Spacer(),
                  Text(
                    'Tap point to switch semester',
                    style: TextStyle(
                      fontSize: 11,
                      color: CuPalette.tertiaryLabel(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 184,
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Builder(builder: (_) {
                    final allGpa = [
                      for (final r in results) r.sgpa,
                      for (final r in results) r.cgpa,
                    ];
                    final minGpa = allGpa.reduce((a, b) => a < b ? a : b);
                    final chartMinY =
                        (minGpa - 0.8).floorToDouble().clamp(4.0, 7.0);
                    final blue = CuPalette.blue(context);
                    final pink = CuPalette.pink(context);
                    return LineChart(
                      LineChartData(
                        minY: chartMinY,
                        maxY: 10.0,
                        lineTouchData: LineTouchData(
                          touchCallback: (event, response) {
                            if (event is FlTapUpEvent &&
                                response?.lineBarSpots != null &&
                                response!.lineBarSpots!.isNotEmpty) {
                              final tapped = response.lineBarSpots!.first.x
                                  .round()
                                  .clamp(0, results.length - 1);
                              if (tapped != activeIdx) {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedSemesterIndex = tapped);
                              }
                            }
                          },
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipItems: (spots) => spots.map((sp) {
                              final idx =
                                  sp.x.round().clamp(0, results.length - 1);
                              final kind = sp.barIndex == 0 ? 'SGPA' : 'CGPA';
                              return LineTooltipItem(
                                '${results[idx].semester} • $kind ${sp.y.toStringAsFixed(2)}',
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: 1,
                          getDrawingHorizontalLine: (_) => FlLine(
                            color: CuPalette.separator(context),
                            strokeWidth: 0.6,
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 28,
                              interval: 1,
                              getTitlesWidget: (v, _) => Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Text(
                                  v.toInt().toString(),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: CuPalette.secondaryLabel(context),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              interval: 1,
                              reservedSize: 26,
                              getTitlesWidget: (v, _) {
                                if ((v - v.round()).abs() > 0.01) {
                                  return const SizedBox.shrink();
                                }
                                final i = v.round();
                                if (i < 0 || i >= results.length) {
                                  return const SizedBox.shrink();
                                }
                                final isActive = i == activeIdx;
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    results[i].semester,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: isActive
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isActive
                                          ? blue
                                          : CuPalette.secondaryLabel(context),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < results.length; i++)
                                FlSpot(i.toDouble(), results[i].sgpa),
                            ],
                            isCurved: true,
                            color: blue,
                            barWidth: 2.8,
                            dotData: FlDotData(
                              show: true,
                              getDotPainter: (spot, _, __, index) =>
                                  FlDotCirclePainter(
                                radius: index == activeIdx ? 4.5 : 3.0,
                                color: blue,
                                strokeWidth: index == activeIdx ? 2.0 : 0.0,
                                strokeColor: CuPalette.cardBg(context),
                              ),
                            ),
                            belowBarData: BarAreaData(
                              show: true,
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  blue.withValues(alpha: isDark ? 0.22 : 0.16),
                                  blue.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < results.length; i++)
                                FlSpot(i.toDouble(), results[i].cgpa),
                            ],
                            isCurved: true,
                            color: pink,
                            barWidth: 2.4,
                            dashArray: [5, 4],
                            dotData: FlDotData(
                              show: true,
                              getDotPainter: (spot, _, __, index) =>
                                  FlDotCirclePainter(
                                radius: index == activeIdx ? 4.0 : 2.6,
                                color: pink,
                                strokeWidth: index == activeIdx ? 2.0 : 0.0,
                                strokeColor: CuPalette.cardBg(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
            ],
          ],
        ),
      ),

      if (results.isEmpty) ...[
        const SizedBox(height: 12),
        EmptyHint(
          icon: Icons.school_outlined,
          title: 'No results loaded yet — pull to refresh',
          subtitle: resWarn ??
              'Semester results will appear here once CUIMS responds.',
          action: OutlinedButton.icon(
            onPressed: () => ref
                .read(appControllerProvider.notifier)
                .refreshMarksAndResults(),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh'),
          ),
        ),
      ],

      // Horizontal Semester Pill Strip + Grade Profile Summary + Inset Grade List
      if (activeSem != null) ...[
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < results.length; i++) ...[
                _SemesterPillChip(
                  label: results[i].semester,
                  selected: i == activeIdx,
                  onTap: () {
                    if (i != activeIdx) {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedSemesterIndex = i);
                    }
                  },
                ),
                if (i < results.length - 1) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Text(
                blurred
                    ? 'SGPA •.••'
                    : 'SGPA ${activeSem.sgpa.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                  color: CuPalette.label(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              Text(
                '${activeSem.subjects.length} subject${activeSem.subjects.length == 1 ? '' : 's'} · ${formatCredits(activeSem.totalCredits)} cr',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: CuPalette.secondaryLabel(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        if (!blurred && gradeProfile.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (grade, count) in gradeProfile)
                StatusPill(
                  label: '$count $grade',
                  color: letterGradeColor(context, grade),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (activeSem.subjects.isEmpty)
          CuGroupedCard(
            child: Text(
              'No subject grade entries recorded for ${activeSem.semester}.',
              style: TextStyle(
                fontSize: 13.5,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
          )
        else
          CuInsetGroupedList(
            dividerIndent: 66,
            children: [
              for (final sg in activeSem.subjects)
                _GradeRow(subject: sg, blurred: blurred),
            ],
          ),
      ],

      // Collapsible What-If & Target CGPA Studio
      if (results.isNotEmpty || simCourses.isNotEmpty) ...[
        const SizedBox(height: 16),
        GpaStudioCard(
          completedSemesters: results,
          currentCgpa: results.isEmpty ? 0.0 : snap.latestCgpa,
          simCourses: simCourses,
          whatIfGrades: _whatIfGrades,
          blurred: blurred,
          onGradeChanged: (code, grade) {
            setState(() => _whatIfGrades[code] = grade);
          },
        ),
      ],
    ];
  }

  List<(String, int)> _buildGradeProfile(List<SubjectGrade> subjects) {
    final counts = <String, int>{};
    for (final sg in subjects) {
      final key = sg.grade.trim().toUpperCase();
      if (key.isEmpty) continue;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final ordered = <(String, int)>[];
    for (final g in GpaCalculator.orderedGrades) {
      final c = counts.remove(g);
      if (c != null && c > 0) ordered.add((g, c));
    }
    for (final entry in counts.entries) {
      if (entry.value > 0) ordered.add((entry.key, entry.value));
    }
    return ordered;
  }
}

class _SemesterPillChip extends StatelessWidget {
  const _SemesterPillChip({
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
    final bg = selected
        ? blue
        : CuPalette.secondaryFill(context)
            .withValues(alpha: CuPalette.isDark(context) ? 0.85 : 0.72);
    final fg = selected ? Colors.white : CuPalette.label(context);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _GradeRow extends StatelessWidget {
  const _GradeRow({required this.subject, required this.blurred});

  final SubjectGrade subject;
  final bool blurred;

  @override
  Widget build(BuildContext context) {
    final grade = subject.grade.trim().toUpperCase();
    final isDark = CuPalette.isDark(context);
    final badgeColor = blurred
        ? CuPalette.secondaryLabel(context)
        : letterGradeColor(context, grade);
    final passOnly = isPassOnlyGrade(grade);
    final pts = subject.gradePoints ?? GpaCalculator.pointsForGrade(grade);
    final subtitleParts = [
      '${formatCredits(subject.credits)} credits',
      if (subject.subjectCode.trim().isNotEmpty) subject.subjectCode.trim(),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: badgeColor.withValues(alpha: isDark ? 0.2 : 0.13),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              blurred ? '•' : grade,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: badgeColor,
              ),
            ),
          ),
          const SizedBox(width: 12),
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
                const SizedBox(height: 2),
                Text(
                  subtitleParts,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            blurred
                ? '•'
                : (passOnly ? 'Pass' : '${formatCredits(pts)} pts'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: CuPalette.secondaryLabel(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: CuPalette.secondaryLabel(context),
            ),
          ),
        ],
      );
}

class _MarksAccordionRow extends StatelessWidget {
  const _MarksAccordionRow({
    super.key,
    required this.marks,
    required this.blurred,
    required this.isExpanded,
    required this.isHighlighted,
    required this.onToggle,
  });

  final SubjectMarks marks;
  final bool blurred;
  final bool isExpanded;
  final bool isHighlighted;
  final VoidCallback onToggle;

  String? _buildEstTargetText() {
    if (blurred || marks.totalMax <= 0 || marks.totalMax > 60) return null;
    final estMax = 100.0 - marks.totalMax;
    if (estMax <= 0) return null;

    String fmtNeed(double targetPct) {
      final needed = targetPct - marks.totalObtained;
      if (needed <= 0) return 'Secured';
      if (needed > estMax) return '—';
      return '≥ ${needed.ceil()}';
    }

    return 'EST est. /${formatMarkValue(estMax)}: A ${fmtNeed(75)} · A+ ${fmtNeed(85)}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final scoreColor = blurred
        ? CuPalette.secondaryLabel(context)
        : marksScoreColor(context, marks.percentage);
    final count = marks.components.length;
    final estText = _buildEstTargetText();
    final metaParts = [
      if (marks.subjectCode.trim().isNotEmpty) marks.subjectCode.trim(),
      '$count assessment${count == 1 ? '' : 's'}',
    ].join(' · ');

    return ColoredBox(
      color: isHighlighted
          ? scoreColor.withValues(alpha: isDark ? 0.12 : 0.06)
          : Colors.transparent,
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          marks.subjectName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: CuType.rowTitle.copyWith(
                            color: CuPalette.label(context),
                            height: 1.24,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          metaParts,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: CuPalette.secondaryLabel(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  StatusPill(
                    label: blurred
                        ? '••%'
                        : '${marks.percentage.toStringAsFixed(1)}%',
                    color: scoreColor,
                  ),
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0.0,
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
            child: !isExpanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 13),
                    child: Column(
                      children: [
                        Divider(
                          height: 0.6,
                          thickness: 0.6,
                          color: CuPalette.separator(context),
                        ),
                        const SizedBox(height: 8),
                        for (final c in marks.components)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              children: [
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: blurred
                                        ? CuPalette.tertiaryLabel(context)
                                        : marksScoreColor(
                                            context, c.percentage),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    c.title,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: CuPalette.label(context),
                                    ),
                                  ),
                                ),
                                Text.rich(
                                  TextSpan(
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    children: [
                                      TextSpan(
                                        text: blurred
                                            ? '••'
                                            : formatMarkValue(c.obtained),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: CuPalette.label(context),
                                        ),
                                      ),
                                      TextSpan(
                                        text: blurred
                                            ? ' / ••'
                                            : ' / ${formatMarkValue(c.maxMarks)}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w400,
                                          color:
                                              CuPalette.secondaryLabel(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: CuPalette.secondaryFill(context)
                                .withValues(alpha: isDark ? 0.55 : 0.45),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text.rich(
                                TextSpan(
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                  children: [
                                    TextSpan(
                                      text: 'Total: ',
                                      style: TextStyle(
                                        color:
                                            CuPalette.secondaryLabel(context),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    TextSpan(
                                      text: blurred
                                          ? 'Hidden'
                                          : formatMarkValue(
                                              marks.totalObtained),
                                      style: TextStyle(
                                        color: CuPalette.label(context),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    if (!blurred)
                                      TextSpan(
                                        text:
                                            ' / ${formatMarkValue(marks.totalMax)}',
                                        style: TextStyle(
                                          color:
                                              CuPalette.secondaryLabel(context),
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (estText != null)
                                Text(
                                  estText,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: CuPalette.blue(context),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
