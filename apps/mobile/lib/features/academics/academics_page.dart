import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';

enum _AcademicsTab { marks, results }

class AcademicsPage extends ConsumerStatefulWidget {
  const AcademicsPage({super.key});

  @override
  ConsumerState<AcademicsPage> createState() => _AcademicsPageState();
}

class _AcademicsPageState extends ConsumerState<AcademicsPage> {
  final Map<String, String> _whatIfGrades = {};
  _AcademicsTab _tab = _AcademicsTab.marks;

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
              ..._buildMarksSections(snap.marks, hideCgpa, state.syncWarnings)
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

    final isDark = CuPalette.isDark(context);
    final activeSessionRaw = marks
        .map((m) => m.semester.trim())
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final activeSession = activeSessionRaw.isEmpty
        ? ''
        : (RegExp(r'^\d+$').hasMatch(activeSessionRaw)
            ? 'Sem $activeSessionRaw'
            : activeSessionRaw);
    final scrollableMarks = marks.length > 5;
    final chartWidth = scrollableMarks ? (marks.length * 56.0) : null;

    return [
      CuGroupedCard(
        padding: const EdgeInsets.fromLTRB(12, 16, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'SUBJECT PERFORMANCE (%)',
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                  if (activeSession.isNotEmpty)
                    StatusPill(
                      label: activeSession,
                      color: CuPalette.blue(context),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 196,
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final chart = BarChart(
                    BarChartData(
                      maxY: 100,
                      barTouchData: BarTouchData(
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipItem: (group, groupIndex, rod, rodIndex) {
                            final m = marks[group.x];
                            return BarTooltipItem(
                              '${m.subjectCode}\n${rod.toY.toStringAsFixed(1)}%',
                              const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            );
                          },
                        ),
                      ),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 25,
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
                            reservedSize: 30,
                            interval: 25,
                            getTitlesWidget: (v, _) => Text(
                              '${v.toInt()}',
                              style: TextStyle(
                                fontSize: 10,
                                color: CuPalette.secondaryLabel(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 26,
                            getTitlesWidget: (value, meta) {
                              final idx = value.toInt();
                              if (idx < 0 || idx >= marks.length) {
                                return const SizedBox.shrink();
                              }
                              final code = marks[idx].subjectCode;
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  code.length > 6
                                      ? code.substring(code.length - 3)
                                      : code,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: CuPalette.secondaryLabel(context),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: List.generate(marks.length, (i) {
                        final pct = blurred ? 0.0 : marks[i].percentage;
                        return BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: pct,
                              width: 18,
                              color: CuPalette.attendanceColor(
                                pct,
                                75,
                                dark: isDark,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ],
                        );
                      }),
                    ),
                  );
                  if (!scrollableMarks) return chart;
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: chartWidth!.clamp(constraints.maxWidth, 2400),
                      child: chart,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      const CuSectionHeader(
        title: 'Assessments',
        padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
      ),
      for (final m in marks)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: CuGroupedCard(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.subjectName,
                            style: CuType.rowTitle.copyWith(
                              color: CuPalette.label(context),
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            m.subjectCode,
                            style: TextStyle(
                              fontSize: 12,
                              color: CuPalette.secondaryLabel(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    StatusPill(
                      label: blurred
                          ? 'Hidden'
                          : '${m.totalObtained.toStringAsFixed(1)} / ${m.totalMax.toStringAsFixed(0)}',
                      color: CuPalette.blue(context),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(height: 0.6, color: CuPalette.separator(context)),
                const SizedBox(height: 8),
                for (final c in m.components)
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
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        CuSlimProgressBar(
                          progress: blurred || c.maxMarks <= 0
                              ? 0
                              : (c.obtained / c.maxMarks),
                          color: CuPalette.attendanceColor(
                            c.percentage,
                            75,
                            dark: isDark,
                          ),
                          height: 4.5,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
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
