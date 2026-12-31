import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../shell/main_shell.dart';
import 'result_merger.dart';
import 'widgets/gpa_studio_card.dart';
import 'widgets/internal_standing_card.dart';
import 'widgets/semester_credit_ledger.dart';

enum _AcademicsTab { marks, results }

enum _ResultsViewMode { overview, sessions, reappear }

class _HorizontalRevealClipper extends CustomClipper<Rect> {
  const _HorizontalRevealClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * fraction.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(covariant _HorizontalRevealClipper oldClipper) =>
      oldClipper.fraction != fraction;
}

class AcademicsPage extends ConsumerStatefulWidget {
  const AcademicsPage({
    super.key,
    this.initialTab,
    this.tabRequestId,
  });

  final String? initialTab;
  final String? tabRequestId;

  @override
  ConsumerState<AcademicsPage> createState() => _AcademicsPageState();
}

class _AcademicsPageState extends ConsumerState<AcademicsPage>
    with SingleTickerProviderStateMixin {
  final Map<String, String> _whatIfGrades = {};
  final Set<String> _expandedSubjectCodes = {};
  final Map<String, GlobalKey> _subjectCardKeys = {};
  String? _highlightedSubjectCode;
  int? _selectedSemesterIndex;
  _ResultsViewMode _resultsView = _ResultsViewMode.overview;
  late _AcademicsTab _tab = _parseInitialTab(widget.initialTab);
  AnimationController? _trendCtrl;
  bool _trendStarted = false;

  void _ensureTrendStarted() {
    if (_trendStarted) return;
    _trendStarted = true;
    _trendCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (isReducedMotion(context)) {
        _trendCtrl?.value = 1.0;
      } else {
        _trendCtrl?.forward();
      }
    });
  }

  @override
  void dispose() {
    _trendCtrl?.dispose();
    super.dispose();
  }

  static _AcademicsTab _parseInitialTab(String? raw) =>
      raw == 'results' ? _AcademicsTab.results : _AcademicsTab.marks;

  @override
  void didUpdateWidget(covariant AcademicsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != null &&
        (widget.initialTab != oldWidget.initialTab ||
            widget.tabRequestId != oldWidget.tabRequestId)) {
      _tab = _parseInitialTab(widget.initialTab);
    }
  }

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
                CuAnimatedRefreshButton(
                  tooltip: 'Refresh marks & results',
                  isLoading: state.isSectionBusy('marks') ||
                      state.isSectionBusy('results'),
                  completedSeq: state.completedSeqFor('marks') +
                      state.completedSeqFor('results'),
                  size: 21,
                  onPressed: () => ref
                      .read(appControllerProvider.notifier)
                      .refreshMarksAndResults(),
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
              ..._buildResultsSections(state, snap, hideCgpa),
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
          action: Consumer(
            builder: (_, aRef, __) {
              final st = aRef.watch(appControllerProvider);
              return CuAnimatedRefreshButton(
                label: 'Refresh',
                size: 18,
                isLoading: st.isSectionBusy('marks'),
                completedSeq: st.completedSeqFor('marks'),
                onPressed: () => aRef
                    .read(appControllerProvider.notifier)
                    .refreshMarksAndResults(),
              );
            },
          ),
        ),
      ];
    }

    final activeSessionRaw = marks
        .map((m) => m.semester.trim())
        .firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final isRawNumericSession = RegExp(
      r'^(?:session\s*)?\d{4,}$',
      caseSensitive: false,
    ).hasMatch(activeSessionRaw);
    final activeSession = (activeSessionRaw.isEmpty || isRawNumericSession)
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
    AppState appState,
    AcademicSnapshot snap,
    bool blurred,
  ) {
    final finalResults = snap.results;
    final sessionResults = appState.sessionResults;
    final merged = ResultMerger.merge(
      finalResults: finalResults,
      sessionResults: sessionResults,
    );
    final resWarn = appState.syncWarnings
        .where((w) => w.toLowerCase().contains('result'))
        .firstOrNull;
    final simCourses = snap.courses.where((c) => c.credits > 0).toList();
    if (merged.overviewSemesters.isEmpty &&
        merged.allSessions.isEmpty &&
        simCourses.isEmpty) {
      return [
        const SizedBox(height: 60),
        EmptyHint(
          icon: Icons.school_outlined,
          title: 'No results loaded yet',
          subtitle: resWarn ??
              'Pull to refresh or tap below to sync semester grades & CGPA.',
          action: Consumer(
            builder: (_, aRef, __) {
              final st = aRef.watch(appControllerProvider);
              return CuAnimatedRefreshButton(
                label: 'Refresh',
                size: 18,
                isLoading: st.isSectionBusy('results'),
                completedSeq: st.completedSeqFor('results'),
                onPressed: () => aRef
                    .read(appControllerProvider.notifier)
                    .refreshMarksAndResults(),
              );
            },
          ),
        ),
      ];
    }

    final chronoFinals = merged.finalSemestersChronological;
    final cgpaDelta = chronoFinals.length >= 2 &&
            chronoFinals.last.cgpa != null &&
            chronoFinals[chronoFinals.length - 2].cgpa != null
        ? chronoFinals.last.cgpa! - chronoFinals[chronoFinals.length - 2].cgpa!
        : null;
    final sgpaDelta = chronoFinals.length >= 2 &&
            chronoFinals.last.officialSgpa != null &&
            chronoFinals[chronoFinals.length - 2].officialSgpa != null
        ? chronoFinals.last.officialSgpa! -
            chronoFinals[chronoFinals.length - 2].officialSgpa!
        : null;
    final String? deltaLabel;
    final Color? deltaColor;
    if (!blurred && cgpaDelta != null && cgpaDelta.abs() >= 0.005) {
      deltaLabel = '${cgpaDelta >= 0 ? '+' : ''}${cgpaDelta.toStringAsFixed(2)}';
      deltaColor = cgpaDelta >= 0
          ? CuPalette.green(context)
          : CuPalette.orange(context);
    } else if (!blurred && sgpaDelta != null && sgpaDelta.abs() >= 0.005) {
      deltaLabel =
          'SGPA ${sgpaDelta >= 0 ? '+' : ''}${sgpaDelta.toStringAsFixed(2)}';
      deltaColor = sgpaDelta >= 0
          ? CuPalette.green(context)
          : CuPalette.orange(context);
    } else {
      deltaLabel = null;
      deltaColor = null;
    }

    final overview = merged.overviewSemesters;
    final activeIdx = overview.isEmpty
        ? -1
        : (_selectedSemesterIndex ?? 0).clamp(0, overview.length - 1);
    final activeSem = activeIdx >= 0 ? overview[activeIdx] : null;
    final activeChartIdx = activeSem == null
        ? -1
        : chronoFinals.indexWhere(
            (s) =>
                ResultMerger.normalizeSemKey(s.semester) ==
                ResultMerger.normalizeSemKey(activeSem.semester),
          );
    final isDark = CuPalette.isDark(context);
    final effectiveView =
        (!merged.hasReappear && _resultsView == _ResultsViewMode.reappear)
            ? _ResultsViewMode.overview
            : _resultsView;
    final totalCr = merged.totalCredits;
    final totalCreditWord =
        (totalCr - 1.0).abs() < 0.05 ? 'Credit' : 'Credits';
    final declaredPillText = merged.hasUnmergedSemester
        ? (merged.estimatedCgpa != null
            ? '${merged.newestUnmergedSemesterLabel} Declared · Est. CGPA ${merged.estimatedCgpa!.toStringAsFixed(2)}'
            : '${merged.newestUnmergedSemesterLabel} Declared')
        : null;

    return [
      // Top Official CGPA & Scan All Sessions Card
      CuGroupedCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  'CGPA',
                  style: CuType.kicker.copyWith(
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
                const Spacer(),
                Flexible(
                  child: _ScanAllSessionsButton(
                    isScanning: appState.isScanningAllSessions,
                    onTap: () => ref
                        .read(appControllerProvider.notifier)
                        .scanAllResultSessions(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                (blurred || merged.officialCgpa <= 0)
                    ? Text(
                        blurred ? '•.••' : '—',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.7,
                          height: 1.05,
                          color: CuPalette.label(context),
                          fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      )
                    : CuAnimatedNumber(
                        value: merged.officialCgpa,
                        builder: (_, v) => Text(
                          v.toStringAsFixed(2),
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.7,
                            height: 1.05,
                            color: CuPalette.label(context),
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                const SizedBox(width: 4),
                Text(
                  '/ 10',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (totalCr > 0)
                  Text(
                    '${formatCredits(totalCr)} $totalCreditWord',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (deltaLabel != null && deltaColor != null)
                  StatusPill(
                    label: deltaLabel,
                    color: deltaColor,
                  ),
                if (declaredPillText != null && !blurred)
                  StatusPill(
                    label: declaredPillText,
                    color: CuPalette.blue(context),
                  ),
              ],
            ),
            if (appState.isScanningAllSessions &&
                appState.sessionScanProgress.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                appState.sessionScanProgress,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: CuPalette.tertiaryLabel(context),
                ),
              ),
            ],
            if (chronoFinals.length >= 2 && !blurred) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _LegendDot(
                          label: 'SGPA',
                          color: CuPalette.blue(context),
                        ),
                        const SizedBox(width: 14),
                        _LegendDot(
                          label: 'CGPA',
                          color: CuPalette.pink(context),
                        ),
                      ],
                    ),
                    Text(
                      'Tap point to switch semester',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 122,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Builder(builder: (_) {
                    _ensureTrendStarted();
                    final allGpa = [
                      for (final r in chronoFinals) r.displaySgpa,
                      for (final r in chronoFinals) r.cgpa ?? r.displaySgpa,
                    ];
                    final minGpa = allGpa.reduce((a, b) => a < b ? a : b);
                    final maxGpa = allGpa.reduce((a, b) => a > b ? a : b);
                    final chartMinY =
                        (((minGpa - 0.25) * 2).floor() / 2.0).clamp(0.0, 9.0);
                    final chartMaxY =
                        (((maxGpa + 0.25) * 2).ceil() / 2.0)
                            .clamp(chartMinY + 1.0, 10.0);
                    final yInterval =
                        (chartMaxY - chartMinY) > 3.0 ? 1.0 : 0.5;
                    final blue = CuPalette.blue(context);
                    final pink = CuPalette.pink(context);
                    final ctrl = _trendCtrl;
                    return AnimatedBuilder(
                      animation:
                          ctrl ?? const AlwaysStoppedAnimation<double>(1.0),
                      builder: (_, child) {
                        final raw = ctrl?.value ?? 1.0;
                        final t = Curves.easeOutCubic.transform(raw);
                        if (t >= 0.999) return child!;
                        return ClipRect(
                          clipper: _HorizontalRevealClipper(t),
                          child: child,
                        );
                      },
                      child: LineChart(
                        LineChartData(
                          minX: -0.25,
                          maxX: (chronoFinals.length - 1) + 0.25,
                          minY: chartMinY,
                          maxY: chartMaxY,
                          lineTouchData: LineTouchData(
                            touchCallback: (event, response) {
                              if (event is FlTapUpEvent &&
                                  response?.lineBarSpots != null &&
                                  response!.lineBarSpots!.isNotEmpty) {
                                final tapped = response.lineBarSpots!.first.x
                                    .round()
                                    .clamp(0, chronoFinals.length - 1);
                                final semKey = ResultMerger.normalizeSemKey(
                                  chronoFinals[tapped].semester,
                                );
                                final ovIdx = overview.indexWhere(
                                  (o) =>
                                      ResultMerger.normalizeSemKey(o.semester) ==
                                      semKey,
                                );
                                if (ovIdx >= 0 && ovIdx != activeIdx) {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _resultsView = _ResultsViewMode.overview;
                                    _selectedSemesterIndex = ovIdx;
                                  });
                                }
                              }
                            },
                            touchTooltipData: LineTouchTooltipData(
                              getTooltipItems: (spots) => spots.map((sp) {
                                final idx = sp.x
                                    .round()
                                    .clamp(0, chronoFinals.length - 1);
                                final kind =
                                    sp.barIndex == 0 ? 'SGPA' : 'CGPA';
                                return LineTooltipItem(
                                  '${chronoFinals[idx].semester} • $kind ${sp.y.toStringAsFixed(2)}',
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
                            horizontalInterval: yInterval,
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
                                reservedSize: 32,
                                interval: yInterval,
                                getTitlesWidget: (v, meta) {
                                  final steps = (v - chartMinY) / yInterval;
                                  if ((steps - steps.round()).abs() > 0.02) {
                                    return const SizedBox.shrink();
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: Text(
                                      v.toStringAsFixed(1),
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color:
                                            CuPalette.secondaryLabel(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  );
                                },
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
                                  if (i < 0 || i >= chronoFinals.length) {
                                    return const SizedBox.shrink();
                                  }
                                  final isActive = i == activeChartIdx;
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      chronoFinals[i].semester,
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
                                for (var i = 0; i < chronoFinals.length; i++)
                                  FlSpot(
                                    i.toDouble(),
                                    chronoFinals[i].displaySgpa,
                                  ),
                              ],
                              isCurved: true,
                              color: blue,
                              barWidth: 2.8,
                              dotData: FlDotData(
                                show: true,
                                getDotPainter: (spot, _, __, index) =>
                                    FlDotCirclePainter(
                                  radius: index == activeChartIdx ? 4.5 : 3.0,
                                  color: blue,
                                  strokeWidth:
                                      index == activeChartIdx ? 2.0 : 0.0,
                                  strokeColor: CuPalette.cardBg(context),
                                ),
                              ),
                              belowBarData: BarAreaData(
                                show: true,
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    blue.withValues(
                                        alpha: isDark ? 0.22 : 0.16),
                                    blue.withValues(alpha: 0.0),
                                  ],
                                ),
                              ),
                            ),
                            LineChartBarData(
                              spots: [
                                for (var i = 0; i < chronoFinals.length; i++)
                                  FlSpot(
                                    i.toDouble(),
                                    chronoFinals[i].cgpa ??
                                        chronoFinals[i].displaySgpa,
                                  ),
                              ],
                              isCurved: true,
                              color: pink,
                              barWidth: 2.4,
                              dashArray: [5, 4],
                              dotData: FlDotData(
                                show: true,
                                getDotPainter: (spot, _, __, index) =>
                                    FlDotCirclePainter(
                                  radius: index == activeChartIdx ? 4.0 : 2.6,
                                  color: pink,
                                  strokeWidth:
                                      index == activeChartIdx ? 2.0 : 0.0,
                                  strokeColor: CuPalette.cardBg(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ],
        ),
      ),

      const SizedBox(height: 12),
      CuSegmentedControl<_ResultsViewMode>(
        segments: [
          const (_ResultsViewMode.overview, 'Overview'),
          const (_ResultsViewMode.sessions, 'Sessions'),
          if (merged.hasReappear) const (_ResultsViewMode.reappear, 'Reappear'),
        ],
        selected: effectiveView,
        onChanged: (v) => setState(() => _resultsView = v),
      ),

      if (effectiveView == _ResultsViewMode.overview) ...[
        if (overview.isEmpty) ...[
          const SizedBox(height: 12),
          EmptyHint(
            icon: Icons.school_outlined,
            title: 'No results loaded yet — pull to refresh',
            subtitle: resWarn ??
                'Semester results will appear here once CUIMS responds.',
            action: Consumer(
              builder: (_, aRef, __) {
                final st = aRef.watch(appControllerProvider);
                return CuAnimatedRefreshButton(
                  label: 'Refresh',
                  size: 18,
                  isLoading: st.isSectionBusy('results'),
                  completedSeq: st.completedSeqFor('results'),
                  onPressed: () => aRef
                      .read(appControllerProvider.notifier)
                      .refreshMarksAndResults(),
                );
              },
            ),
          ),
        ],
        if (activeSem != null) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < overview.length; i++) ...[
                  _SemesterPillChip(
                    label: overview[i].semester,
                    selected: i == activeIdx,
                    showSessionDot: overview[i].isUnmergedSession,
                    onTap: () {
                      if (i != activeIdx) {
                        HapticFeedback.selectionClick();
                        setState(() => _selectedSemesterIndex = i);
                      }
                    },
                  ),
                  if (i < overview.length - 1) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SemesterCreditLedger(
            semester: activeSem.toSemesterResult(
              fallbackCgpa: merged.officialCgpa,
            ),
            blurred: blurred,
            sessionBadge:
                activeSem.sessionTag.isNotEmpty ? activeSem.sessionTag : null,
            isEstimatedSgpa: activeSem.isEstimatedSgpa,
            hasSgpa: activeSem.officialSgpa != null ||
                activeSem.estimatedSgpa != null,
          ),
        ],
        if (finalResults.isNotEmpty || simCourses.isNotEmpty) ...[
          const SizedBox(height: 14),
          GpaStudioCard(
            completedSemesters: finalResults,
            currentCgpa: merged.officialCgpa,
            simCourses: simCourses,
            whatIfGrades: _whatIfGrades,
            blurred: blurred,
            onGradeChanged: (code, grade) {
              setState(() => _whatIfGrades[code] = grade);
            },
          ),
        ],
      ] else if (effectiveView == _ResultsViewMode.sessions) ...[
        if (merged.allSessions.isEmpty) ...[
          const SizedBox(height: 12),
          EmptyHint(
            icon: Icons.history_edu_outlined,
            title: 'No session results cached yet',
            subtitle:
                'Tap Scan All Sessions above to fetch Regular, Reappear, and Improvement records with Int/Ext marks.',
            action: TextButton(
              onPressed: appState.isScanningAllSessions
                  ? null
                  : () => ref
                      .read(appControllerProvider.notifier)
                      .scanAllResultSessions(),
              child: const Text('Scan All Sessions'),
            ),
          ),
        ] else
          for (final entry in merged.allSessions) ...[
            const SizedBox(height: 12),
            _SessionResultCard(entry: entry, blurred: blurred),
          ],
      ] else ...[
        for (final entry in merged.reappearSessions) ...[
          const SizedBox(height: 12),
          _SessionResultCard(entry: entry, blurred: blurred),
        ],
      ],
    ];
  }
}

class _ScanAllSessionsButton extends StatelessWidget {
  const _ScanAllSessionsButton({
    required this.isScanning,
    required this.onTap,
  });

  final bool isScanning;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final blue = CuPalette.blue(context);
    final isDark = CuPalette.isDark(context);
    return Material(
      color: blue.withValues(alpha: isDark ? 0.16 : 0.10),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: isScanning ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isScanning)
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: blue,
                  ),
                )
              else
                Icon(Icons.travel_explore_rounded, size: 14, color: blue),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  isScanning ? 'Scanning...' : 'Scan All Sessions',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: blue,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionResultCard extends StatelessWidget {
  const _SessionResultCard({
    required this.entry,
    required this.blurred,
  });

  final SessionResultEntry entry;
  final bool blurred;

  @override
  Widget build(BuildContext context) {
    final kicker = '${entry.session.toUpperCase()} · ${entry.category.toUpperCase()}';
    final isEst = entry.sgpa == null && entry.estimatedSgpa != null;
    final sgpaVal = entry.effectiveSgpa;
    final crWord = 'cr';
    final sgpaLabel = blurred
        ? (isEst ? 'Est. SGPA ••' : 'SGPA ••')
        : (sgpaVal == null
            ? 'SGPA —'
            : '${isEst ? 'Est. SGPA' : 'SGPA'} ${sgpaVal.toStringAsFixed(2)}');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kicker,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${entry.semester} · ${formatCredits(entry.totalCredits)} $crWord',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: CuPalette.tertiaryLabel(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: sgpaLabel,
                color: isEst && !blurred
                    ? CuPalette.orange(context)
                    : CuPalette.blue(context),
              ),
            ],
          ),
        ),
        CuInsetGroupedList(
          dividerIndent: 16,
          children: [
            for (final sg in entry.subjects)
              CreditLedgerRow(subject: sg, blurred: blurred),
          ],
        ),
      ],
    );
  }
}

class _SemesterPillChip extends StatelessWidget {
  const _SemesterPillChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.showSessionDot = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool showSessionDot;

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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (showSessionDot) ...[
                const SizedBox(width: 5),
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : CuPalette.orange(context),
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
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
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Container(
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
