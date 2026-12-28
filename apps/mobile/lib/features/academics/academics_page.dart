import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';
import 'widgets/performance_radar_card.dart';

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
  String? _selectedRadarCode;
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
      _selectedRadarCode = code;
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

  String _formatFreshness(DateTime fetchedAt) {
    final diff = DateTime.now().difference(fetchedAt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    return '${diff.inDays}d ago';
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
                snap.fetchedAt,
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
    DateTime fetchedAt,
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
    final totalExams = marks.fold<int>(0, (s, m) => s + m.components.length);
    final allExpanded = marks.isNotEmpty &&
        marks.every((m) => _expandedSubjectCodes.contains(m.subjectCode));

    return [
      PerformanceRadarCard(
        marks: marks,
        sessionLabel: activeSession,
        blurred: blurred,
        selectedSubjectCode: _selectedRadarCode,
        onSelectSubject: (code) => setState(() => _selectedRadarCode = code),
        onViewSubject: _focusSubjectCard,
      ),
      const SizedBox(height: 12),

      // Compact Metadata Strip
      Row(
        children: [
          _MetaPill(
            icon: Icons.menu_book_outlined,
            label: '${marks.length} subject${marks.length == 1 ? '' : 's'}',
          ),
          const SizedBox(width: 8),
          _MetaPill(
            icon: Icons.description_outlined,
            label: '$totalExams exam${totalExams == 1 ? '' : 's'}',
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _formatFreshness(fetchedAt),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: allExpanded ? 'Collapse all' : 'Expand all',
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
            icon: Icon(
              allExpanded
                  ? Icons.unfold_less_rounded
                  : Icons.unfold_more_rounded,
              size: 20,
              color: CuPalette.blue(context),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),

      // Collapsible Subject Accordion Cards (all collapsed by default)
      for (final m in marks)
        Padding(
          key: _keyForSubject(m.subjectCode),
          padding: const EdgeInsets.only(bottom: 10),
          child: _MarksAccordionCard(
            marks: m,
            blurred: blurred,
            isExpanded: _expandedSubjectCodes.contains(m.subjectCode),
            isHighlighted: _selectedRadarCode == m.subjectCode,
            onToggle: () => _toggleSubject(m.subjectCode),
          ),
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
    if (results.isEmpty && snap.courses.where((c) => c.credits > 0).isEmpty) {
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

    final simCourses = snap.courses.where((c) => c.credits > 0).toList();
    final simSubjects = simCourses
        .map((c) => SubjectGrade(
              subjectCode: c.courseCode,
              subjectName: c.courseName,
              credits: c.credits,
              grade: _whatIfGrades[c.courseCode] ?? 'A',
            ))
        .toList();
    final projSgpa = GpaCalculator.calculateSgpa(simSubjects);
    final projCgpa = GpaCalculator.calculateProjectedCgpa(
      completedSemesters: results,
      simulatedSubjects: simSubjects,
    );
    final delta = results.length >= 2
        ? results.last.cgpa - results[results.length - 2].cgpa
        : null;

    return [
      CuGroupedCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CURRENT CGPA',
                  style: CuType.kicker.copyWith(
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
                const SizedBox(height: 3),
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
                    color: CuPalette.label(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '${results.length} semester${results.length == 1 ? '' : 's'} completed',
                  style: CuType.rowSubtitle.copyWith(
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (!blurred && delta != null)
                  StatusPill(
                    label: '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(2)}',
                    color: delta >= 0
                        ? CuPalette.green(context)
                        : CuPalette.orange(context),
                  ),
                if (simCourses.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  StatusPill(
                    label: blurred
                        ? 'Hidden'
                        : 'Projected ${projCgpa.toStringAsFixed(2)}',
                    color: CuPalette.blue(context),
                  ),
                ],
              ],
            ),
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
      if (results.length >= 2 && !blurred) ...[
        const CuSectionHeader(
          title: 'SGPA & CGPA Trend',
          padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
        ),
        CuGroupedCard(
          padding: const EdgeInsets.fromLTRB(10, 14, 18, 12),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 10),
                child: Row(
                  children: [
                    _LegendDot(label: 'SGPA', color: CuPalette.blue(context)),
                    const SizedBox(width: 14),
                    _LegendDot(label: 'CGPA', color: CuPalette.pink(context)),
                  ],
                ),
              ),
              SizedBox(
                height: 192,
                child: Builder(builder: (_) {
                  final allGpa = [
                    for (final r in results) r.sgpa,
                    for (final r in results) r.cgpa,
                  ];
                  final minGpa = allGpa.reduce((a, b) => a < b ? a : b);
                  final chartMinY =
                      (minGpa - 0.8).floorToDouble().clamp(4.0, 7.0);
                  return LineChart(
                    LineChartData(
                      minY: chartMinY,
                      maxY: 10.0,
                      lineTouchData: LineTouchData(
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
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  results[i].semester,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: CuPalette.secondaryLabel(context),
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
                          color: CuPalette.blue(context),
                          barWidth: 2.8,
                          dotData: const FlDotData(show: true),
                        ),
                        LineChartBarData(
                          spots: [
                            for (var i = 0; i < results.length; i++)
                              FlSpot(i.toDouble(), results[i].cgpa),
                          ],
                          isCurved: true,
                          color: CuPalette.pink(context),
                          barWidth: 2.4,
                          dashArray: [5, 4],
                          dotData: const FlDotData(show: true),
                        ),
                      ],
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
      ],
      if (results.isNotEmpty) ...[
        const CuSectionHeader(
          title: 'Semester Breakdown',
          padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
        ),
        CuInsetGroupedList(
          dividerIndent: 16,
          children: [
            for (final sem in results.reversed)
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  title: Text(
                    sem.semester,
                    style: CuType.rowTitle.copyWith(
                      color: CuPalette.label(context),
                    ),
                  ),
                  subtitle: Text(
                    blurred
                        ? 'SGPA •.•• · ${sem.totalCredits.toStringAsFixed(0)} cr'
                        : '${sem.sgpa.toStringAsFixed(2)} SGPA · ${sem.totalCredits.toStringAsFixed(0)} cr',
                    style: CuType.rowSubtitle.copyWith(
                      fontSize: 12.5,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  trailing: Text(
                    blurred ? '•.••' : '${sem.cgpa.toStringAsFixed(2)} CGPA',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  children: [
                    for (final sg in sem.subjects)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    sg.subjectName,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    '${sg.subjectCode} · ${sg.credits} cr',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: CuPalette.secondaryLabel(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            StatusPill(
                              label: blurred ? '•' : sg.grade,
                              color: CuPalette.blue(context),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ],
      if (simCourses.isNotEmpty) ...[
        const CuSectionHeader(
          title: 'What-If GPA Studio',
          padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
        ),
        CuGroupedCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      blurred
                          ? 'Simulate grades below'
                          : 'SGPA ${projSgpa.toStringAsFixed(2)}  ·  CGPA ${projCgpa.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: CuPalette.label(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(height: 0.6, color: CuPalette.separator(context)),
              for (final c in simCourses)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${c.courseName} (${c.credits} cr)',
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: CuPalette.secondaryFill(context),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: DropdownButton<String>(
                          value: _whatIfGrades[c.courseCode] ?? 'A',
                          underline: const SizedBox.shrink(),
                          isDense: true,
                          items: GpaCalculator.orderedGrades
                              .map((g) => DropdownMenuItem(
                                    value: g,
                                    child: Text(
                                      g,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _whatIfGrades[c.courseCode] = v);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    ];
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

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: CuPalette.secondaryFill(context).withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13.5, color: CuPalette.secondaryLabel(context)),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: CuPalette.label(context),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
}

class _MarksAccordionCard extends StatelessWidget {
  const _MarksAccordionCard({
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

  @override
  Widget build(BuildContext context) {
    final scoreColor = blurred
        ? CuPalette.secondaryLabel(context)
        : marksScoreColor(context, marks.percentage);
    final examCount = marks.components.length;

    return CuGroupedCard(
      padding: EdgeInsets.zero,
      borderColor: isHighlighted
          ? CuPalette.green(context).withValues(alpha: 0.55)
          : null,
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${marks.subjectName} (${marks.subjectCode})',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: CuType.rowTitle.copyWith(
                            color: CuPalette.label(context),
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Icon(
                              Icons.description_outlined,
                              size: 13.5,
                              color: CuPalette.secondaryLabel(context),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '$examCount exam${examCount == 1 ? '' : 's'}',
                              style: TextStyle(
                                fontSize: 13,
                                color: CuPalette.secondaryLabel(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              '  •  ',
                              style: TextStyle(
                                fontSize: 13,
                                color: CuPalette.tertiaryLabel(context),
                              ),
                            ),
                            Text(
                              blurred
                                  ? '••%'
                                  : '${marks.percentage.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: scoreColor,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 22,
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
                : AnimatedOpacity(
                    duration: const Duration(milliseconds: 200),
                    opacity: isExpanded ? 1.0 : 0.0,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: Column(
                        children: [
                          Divider(
                            height: 0.6,
                            thickness: 0.6,
                            color: CuPalette.separator(context),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Text(
                                'ASSESSMENTS',
                                style: CuType.kicker.copyWith(
                                  fontSize: 10.5,
                                  color: CuPalette.secondaryLabel(context),
                                ),
                              ),
                              const Spacer(),
                              StatusPill(
                                label: blurred
                                    ? 'Hidden'
                                    : '${marks.totalObtained.toStringAsFixed(1)} / ${marks.totalMax.toStringAsFixed(0)}',
                                color: scoreColor,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          for (final c in marks.components)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          c.title,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                                      Text(
                                        blurred
                                            ? '•• / ••'
                                            : '${c.obtained.toStringAsFixed(1)} / ${c.maxMarks.toStringAsFixed(0)}',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  CuSlimProgressBar(
                                    progress: blurred || c.maxMarks <= 0
                                        ? 0
                                        : (c.obtained / c.maxMarks),
                                    color: blurred
                                        ? CuPalette.secondaryFill(context)
                                        : marksScoreColor(context, c.percentage),
                                    height: 4.5,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
