import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class AcademicsPage extends ConsumerStatefulWidget {
  const AcademicsPage({super.key});

  @override
  ConsumerState<AcademicsPage> createState() => _AcademicsPageState();
}

class _AcademicsPageState extends ConsumerState<AcademicsPage> {
  final Map<String, String> _whatIfGrades = {};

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
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Academics'),
          actions: [
            IconButton(
              tooltip: hideCgpa ? 'Show CGPA' : 'Hide CGPA (Privacy)',
              onPressed: () => ref.read(appControllerProvider.notifier).updatePreferences(
                    state.preferences.copyWith(hideCgpa: !hideCgpa),
                  ),
              icon: Icon(hideCgpa ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Marks'),
              Tab(text: 'Results & GPA Studio'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildMarksTab(snap.marks, hideCgpa, state.syncWarnings),
            _buildResultsTab(snap, hideCgpa, state.syncWarnings),
          ],
        ),
      ),
    );
  }

  Widget _buildMarksTab(
    List<SubjectMarks> marks,
    bool blurred,
    List<String> warnings,
  ) {
    final marksWarn = warnings
        .where((w) => w.toLowerCase().contains('marks'))
        .firstOrNull;
    if (marks.isEmpty) {
      return EmptyHint(
        icon: Icons.assessment_outlined,
        title: 'No marks loaded yet',
        subtitle: marksWarn ?? 'Pull to refresh or tap below to fetch internal MST, quiz & assignment marks.',
        action: OutlinedButton.icon(
          onPressed: () => ref.read(appControllerProvider.notifier).refreshMarksAndResults(),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Refresh'),
        ),
      );
    }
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        SurfaceCard(
          padding: const EdgeInsets.fromLTRB(12, 18, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Subject Performance (%)',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (activeSession.isNotEmpty)
                      StatusPill(label: activeSession, color: CuPalette.brand),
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
                            color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
                            strokeWidth: 0.7,
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 32,
                              interval: 25,
                              getTitlesWidget: (v, _) => Text(
                                '${v.toInt()}',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 28,
                              getTitlesWidget: (value, meta) {
                                final idx = value.toInt();
                                if (idx < 0 || idx >= marks.length) return const SizedBox.shrink();
                                final code = marks[idx].subjectCode;
                                return Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    code.length > 6 ? code.substring(code.length - 3) : code,
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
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
                                color: CuPalette.attendanceColor(pct, 75),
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
                        width: chartWidth!.clamp(constraints.maxWidth, 2000),
                        child: chart,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        ...marks.map((m) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SurfaceCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.subjectName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                              Text(m.subjectCode, style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        StatusPill(
                          label: blurred
                              ? 'Hidden'
                              : '${m.totalObtained.toStringAsFixed(1)} / ${m.totalMax.toStringAsFixed(0)}',
                          color: CuPalette.info,
                        ),
                      ],
                    ),
                    const Divider(height: 18),
                    ...m.components.map((c) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(child: Text(c.title, style: const TextStyle(fontSize: 13))),
                              Text(
                                blurred
                                    ? '•• / ••'
                                    : '${c.obtained.toStringAsFixed(1)} / ${c.maxMarks.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        )),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _buildResultsTab(
    AcademicSnapshot snap,
    bool blurred,
    List<String> warnings,
  ) {
    final results = snap.results;
    final resWarn = warnings
        .where((w) => w.toLowerCase().contains('result'))
        .firstOrNull;
    if (results.isEmpty && snap.courses.where((c) => c.credits > 0).isEmpty) {
      return EmptyHint(
        icon: Icons.school_outlined,
        title: 'No results loaded yet',
        subtitle: resWarn ?? 'Pull to refresh or tap below to sync semester grades & CGPA.',
        action: OutlinedButton.icon(
          onPressed: () => ref.read(appControllerProvider.notifier).refreshMarksAndResults(),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Refresh'),
        ),
      );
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        SurfaceCard(
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Current CGPA', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 2),
                  Text(
                    blurred
                        ? '•.••'
                        : (results.isEmpty ? '—' : snap.latestCgpa.toStringAsFixed(2)),
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w900,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${results.length} Semester(s)', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  StatusPill(
                    label: blurred
                        ? 'Hidden'
                        : (simCourses.isEmpty ? '—' : 'Projected ${projCgpa.toStringAsFixed(2)}'),
                    color: CuPalette.safe,
                  ),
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
            subtitle: resWarn ?? 'Semester results will appear here once CUIMS responds.',
            action: OutlinedButton.icon(
              onPressed: () => ref.read(appControllerProvider.notifier).refreshMarksAndResults(),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Refresh'),
            ),
          ),
        ],

        if (results.length >= 2 && !blurred) ...[
          const SectionHeader(title: 'SGPA / CGPA Trend'),
          SurfaceCard(
            padding: const EdgeInsets.fromLTRB(10, 14, 18, 12),
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.only(left: 8, bottom: 10),
                  child: Row(
                    children: [
                      _LegendDot(label: 'SGPA', color: CuPalette.info),
                      SizedBox(width: 14),
                      _LegendDot(label: 'CGPA', color: CuPalette.brand),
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
                    final chartMinY = (minGpa - 0.8).floorToDouble().clamp(4.0, 7.0);
                    return LineChart(
                      LineChartData(
                        minY: chartMinY,
                        maxY: 10.0,
                        lineTouchData: LineTouchData(
                          touchTooltipData: LineTouchTooltipData(
                            getTooltipItems: (spots) => spots.map((sp) {
                              final idx = sp.x.round().clamp(0, results.length - 1);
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
                            color: Theme.of(context).dividerColor.withValues(alpha: 0.4),
                            strokeWidth: 0.7,
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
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
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    fontFeatures: const [FontFeature.tabularFigures()],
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
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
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
                            color: CuPalette.info,
                            barWidth: 2.8,
                            dotData: const FlDotData(show: true),
                          ),
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < results.length; i++)
                                FlSpot(i.toDouble(), results[i].cgpa),
                            ],
                            isCurved: true,
                            color: CuPalette.brand,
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

        // Interactive What-If SGPA / CGPA Studio
        if (simCourses.isNotEmpty) ...[
          const SectionHeader(title: 'What-If SGPA / CGPA Studio'),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        blurred
                            ? 'Simulate grades below'
                            : 'Simulated SGPA: ${projSgpa.toStringAsFixed(2)}  •  New CGPA: ${projCgpa.toStringAsFixed(2)}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 18),
                ...simCourses.map((c) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${c.courseName} (${c.credits} cr)',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          DropdownButton<String>(
                            value: _whatIfGrades[c.courseCode] ?? 'A',
                            underline: const SizedBox(),
                            items: GpaCalculator.orderedGrades
                                .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _whatIfGrades[c.courseCode] = v);
                            },
                          ),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ],

        if (results.isNotEmpty) ...[
          const SectionHeader(title: 'Semester History'),
          ...results.reversed.map((sem) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(top: 6),
                    title: Text('${sem.semester} • ${sem.session}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      blurred
                          ? 'SGPA •.••  |  CGPA •.••'
                          : 'SGPA ${sem.sgpa.toStringAsFixed(2)}  |  CGPA ${sem.cgpa.toStringAsFixed(2)}  |  ${sem.totalCredits.toStringAsFixed(0)} cr',
                    ),
                    children: sem.subjects
                        .map((sg) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(sg.subjectName),
                              subtitle: Text('${sg.subjectCode} • ${sg.credits} credits'),
                              trailing: StatusPill(
                                label: blurred ? '•' : sg.grade,
                                color: CuPalette.info,
                              ),
                            ))
                        .toList(),
                  ),
                ),
              )),
        ],
      ],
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
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
}
