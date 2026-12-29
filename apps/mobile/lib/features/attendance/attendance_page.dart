import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../shell/main_shell.dart';
import 'attendance_helpers.dart';
import 'widgets/goal_picker_sheet.dart';

enum _AttendanceFilter { all, short, safe, muted }

class AttendancePage extends ConsumerStatefulWidget {
  const AttendancePage({super.key});

  @override
  ConsumerState<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends ConsumerState<AttendancePage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _searchOpen = false;
  String _query = '';
  _AttendanceFilter _filter = _AttendanceFilter.all;
  late final AnimationController _revealCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  bool _revealStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_revealStarted) {
      _revealStarted = true;
      if (isReducedMotion(context)) {
        _revealCtrl.value = 1.0;
      } else {
        _revealCtrl.forward();
      }
    }
  }

  @override
  void dispose() {
    _revealCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _setSubjectGoal(AppPreferences prefs, String subjectCode, int? goal) {
    final next = Map<String, int>.from(prefs.subjectGoals);
    final key = normalizeSubjectGoalKey(subjectCode);
    if (goal == null) {
      next.remove(key);
    } else {
      next[key] = goal.clamp(60, 95);
    }
    ref
        .read(appControllerProvider.notifier)
        .updatePreferences(prefs.copyWith(subjectGoals: next));
  }

  void _showSubjectActions(
    BuildContext context,
    SubjectAttendance s,
    AppPreferences prefs,
    bool isMuted,
  ) {
    final globalGoal = prefs.targetAttendance.round().clamp(60, 95);
    final override = prefs.subjectGoals[normalizeSubjectGoalKey(s.subjectCode)];

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      backgroundColor: CuPalette.isDark(context)
          ? CuPalette.darkCanvas
          : CuPalette.lightCanvas,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(
                  s.subjectName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(ctx),
                  ),
                ),
              ),
              CuInsetGroupedList(
                dividerIndent: 52,
                children: [
                  ListTile(
                    leading: CuAppIconBadge(
                      icon: Icons.auto_graph_rounded,
                      color: CuPalette.blue(ctx),
                    ),
                    title: Text(
                      'Open Predictor',
                      style: CuType.rowTitle.copyWith(fontSize: 15),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      context.push(
                        '/attendance/${Uri.encodeComponent(s.subjectCode)}',
                      );
                    },
                  ),
                  ListTile(
                    leading: CuAppIconBadge(
                      icon: Icons.flag_outlined,
                      color: CuPalette.indigoColor(ctx),
                    ),
                    title: Text(
                      'Set Custom Goal',
                      style: CuType.rowTitle.copyWith(fontSize: 15),
                    ),
                    subtitle: Text(
                      override != null
                          ? 'Custom ($override%)'
                          : 'Global ($globalGoal%)',
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      showSubjectGoalPickerSheet(
                        context,
                        subjectName: s.subjectName,
                        globalGoal: globalGoal,
                        currentOverride: override,
                        onSelected: (g) =>
                            _setSubjectGoal(prefs, s.subjectCode, g),
                      );
                    },
                  ),
                  ListTile(
                    leading: CuAppIconBadge(
                      icon: isMuted
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: CuPalette.orange(ctx),
                    ),
                    title: Text(
                      isMuted
                          ? 'Unhide from Overall %'
                          : 'Mute from Overall %',
                      style: CuType.rowTitle.copyWith(fontSize: 15),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      ref
                          .read(appControllerProvider.notifier)
                          .toggleHideSubject(s.subjectCode);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _sortLabel(String sort) => switch (sort) {
        'highest' => 'Highest % ↓',
        'short' => 'Most Short',
        'alpha' => 'A–Z',
        _ => 'Lowest % ↑',
      };

  List<SubjectAttendance> _sortSubjects(
    List<SubjectAttendance> list,
    AppPreferences prefs,
  ) {
    final copy = [...list];
    switch (prefs.attendanceSort) {
      case 'highest':
        copy.sort((a, b) => b.percentage.compareTo(a.percentage));
      case 'short':
        copy.sort((a, b) {
          final needA = a.delivered <= 0
              ? -1
              : AttendancePredictor.mustAttend(
                  effectiveAttended: a.effectiveAttended,
                  delivered: a.delivered,
                  targetPercent:
                      effectiveGoalPercentForSubject(prefs, a.subjectCode),
                );
          final needB = b.delivered <= 0
              ? -1
              : AttendancePredictor.mustAttend(
                  effectiveAttended: b.effectiveAttended,
                  delivered: b.delivered,
                  targetPercent:
                      effectiveGoalPercentForSubject(prefs, b.subjectCode),
                );
          final cmp = needB.compareTo(needA);
          return cmp != 0 ? cmp : a.percentage.compareTo(b.percentage);
        });
      case 'alpha':
        copy.sort((a, b) => a.subjectName.compareTo(b.subjectName));
      default:
        copy.sort((a, b) => a.percentage.compareTo(b.percentage));
    }
    return copy;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(
        icon: Icons.fact_check_outlined,
        title: 'No data',
        subtitle: '',
      );
    }

    final isDark = CuPalette.isDark(context);
    final prefs = state.preferences;
    final globalTarget = prefs.targetAttendance;
    final hideValues = prefs.hideCgpa;
    final hidden = prefs.hiddenSubjectCodes;
    final mutedSubjects =
        snap.attendance.where((s) => hidden.contains(s.subjectCode)).toList();
    final activeSubjects =
        snap.attendance.where((s) => !hidden.contains(s.subjectCode)).toList();

    final effectiveFilter =
        (_filter == _AttendanceFilter.muted && mutedSubjects.isEmpty)
            ? _AttendanceFilter.all
            : _filter;

    final stats = computeOverallAttendance(
      subjects: snap.attendance,
      hiddenCodes: hidden,
      targetPercent: globalTarget,
      subjectGoals: prefs.subjectGoals,
    );
    final overallColor = stats.overallPercentage == null
        ? CuPalette.secondaryLabel(context)
        : CuPalette.attendanceColor(
            stats.overallPercentage!,
            globalTarget,
            dark: isDark,
          );

    // Proportional band counts across active (non-muted) subjects
    var shortBandCount = 0;
    var atGoalBandCount = 0;
    var safeBandCount = 0;
    var pendingBandCount = 0;
    for (final s in activeSubjects) {
      final g = effectiveGoalForSubject(prefs, s.subjectCode);
      switch (classifyAttendanceBand(s, g)) {
        case AttendanceBand.short:
          shortBandCount++;
        case AttendanceBand.atGoal:
          atGoalBandCount++;
        case AttendanceBand.safe:
          safeBandCount++;
        case AttendanceBand.notStarted:
          pendingBandCount++;
      }
    }
    final safeFilterCount = atGoalBandCount + safeBandCount;

    final filtered = snap.attendance.where((s) {
      final isMuted = hidden.contains(s.subjectCode);
      final band =
          classifyAttendanceBand(s, effectiveGoalForSubject(prefs, s.subjectCode));
      if (effectiveFilter == _AttendanceFilter.muted) {
        if (!isMuted) return false;
      } else {
        if (isMuted) return false;
        if (effectiveFilter == _AttendanceFilter.short &&
            band != AttendanceBand.short) {
          return false;
        }
        if (effectiveFilter == _AttendanceFilter.safe &&
            band != AttendanceBand.atGoal &&
            band != AttendanceBand.safe) {
          return false;
        }
      }
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        return s.subjectName.toLowerCase().contains(q) ||
            s.subjectCode.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final sortedFiltered = _sortSubjects(filtered, prefs);
    final shouldGroup = effectiveFilter == _AttendanceFilter.all &&
        _query.isEmpty &&
        prefs.attendanceSort != 'alpha';

    final shortGroup = <SubjectAttendance>[];
    final onTrackGroup = <SubjectAttendance>[];
    final notStartedGroup = <SubjectAttendance>[];
    if (shouldGroup) {
      for (final s in sortedFiltered) {
        final band = classifyAttendanceBand(
          s,
          effectiveGoalForSubject(prefs, s.subjectCode),
        );
        switch (band) {
          case AttendanceBand.short:
            shortGroup.add(s);
          case AttendanceBand.atGoal:
          case AttendanceBand.safe:
            onTrackGroup.add(s);
          case AttendanceBand.notStarted:
            notStartedGroup.add(s);
        }
      }
    }

    Widget buildSortButton() => PopupMenuButton<String>(
          onSelected: (v) {
            HapticFeedback.selectionClick();
            ref.read(appControllerProvider.notifier).updatePreferences(
                  prefs.copyWith(attendanceSort: v),
                );
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'lowest', child: Text('Lowest % ↑')),
            PopupMenuItem(value: 'highest', child: Text('Highest % ↓')),
            PopupMenuItem(value: 'short', child: Text('Most Short')),
            PopupMenuItem(value: 'alpha', child: Text('A–Z')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _sortLabel(prefs.attendanceSort),
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.unfold_more_rounded,
                  size: 14,
                  color: CuPalette.secondaryLabel(context),
                ),
              ],
            ),
          ),
        );

    Widget buildGroupList(List<SubjectAttendance> subjects) =>
        AnimatedBuilder(
          animation: _revealCtrl,
          builder: (_, __) {
            final barT = Curves.easeOutCubic.transform(
              (_revealCtrl.value / (500 / 650)).clamp(0.0, 1.0),
            );
            return CuInsetGroupedList(
              dividerIndent: 16,
              children: [
                for (final s in subjects)
                  _SubjectRow(
                    subject: s,
                    goal: effectiveGoalForSubject(prefs, s.subjectCode),
                    hasCustomGoal: hasCustomGoal(prefs, s.subjectCode),
                    isMuted: hidden.contains(s.subjectCode),
                    hideValues: hideValues,
                    revealFactor: barT,
                    onTap: () => context.push(
                      '/attendance/${Uri.encodeComponent(s.subjectCode)}',
                    ),
                    onLongPress: () => _showSubjectActions(
                      context,
                      s,
                      prefs,
                      hidden.contains(s.subjectCode),
                    ),
                  ),
              ],
            );
          },
        );

    final bottomPad =
        kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;
    final hasMutedTab = mutedSubjects.isNotEmpty;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () =>
              ref.read(appControllerProvider.notifier).refreshAttendance(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
            children: [
              // Top Bar: Title + Search + Predictor + Sort sliders
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      'Attendance',
                      style: CuType.largeTitle.copyWith(
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                  CuAnimatedRefreshButton(
                    tooltip: 'Refresh attendance',
                    size: 20,
                    isLoading: state.isSectionBusy('attendance'),
                    completedSeq: state.completedSeqFor('attendance'),
                    onPressed: () => ref
                        .read(appControllerProvider.notifier)
                        .refreshAttendance(),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _searchOpen ? 'Close search' : 'Search subjects',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _searchOpen = !_searchOpen;
                        if (!_searchOpen) {
                          _searchCtrl.clear();
                          _query = '';
                        }
                      });
                    },
                    icon: Icon(
                      _searchOpen
                          ? Icons.close_rounded
                          : Icons.search_rounded,
                      color: CuPalette.blue(context),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Bunk Predictor',
                    onPressed: () => context.push('/predictor'),
                    icon: Icon(
                      Icons.auto_graph_rounded,
                      color: CuPalette.blue(context),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Sort subjects',
                    icon: Icon(
                      Icons.tune_rounded,
                      color: CuPalette.blue(context),
                    ),
                    onSelected: (v) {
                      ref
                          .read(appControllerProvider.notifier)
                          .updatePreferences(prefs.copyWith(attendanceSort: v));
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'lowest', child: Text('Lowest % ↑')),
                      PopupMenuItem(
                        value: 'highest',
                        child: Text('Highest % ↓'),
                      ),
                      PopupMenuItem(value: 'short', child: Text('Most Short')),
                      PopupMenuItem(value: 'alpha', child: Text('A–Z')),
                    ],
                  ),
                ],
              ),

              // Expandable Search Field (collapsed by default)
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: !_searchOpen
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 2),
                        child: TextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          onChanged: (v) => setState(() => _query = v),
                          decoration: InputDecoration(
                            hintText: 'Search subjects',
                            prefixIcon:
                                const Icon(Icons.search_rounded, size: 19),
                            suffixIcon: _query.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(
                                      Icons.clear_rounded,
                                      size: 18,
                                    ),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _query = '');
                                    },
                                  ),
                            isDense: true,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 10),

              // Overall Summary Card with Proportional Segmented Status Bar
              CuGroupedCard(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // One-shot 650ms sweeping Ring Gauge + counting center %
                        AnimatedBuilder(
                          animation: _revealCtrl,
                          builder: (_, __) {
                            final sweep = Curves.easeOutCubic.transform(_revealCtrl.value);
                            final targetFrac = (!hideValues && stats.overallPercentage != null)
                                ? (stats.overallPercentage! / 100.0).clamp(0.0, 1.0)
                                : 0.0;
                            return SizedBox(
                              width: 56,
                              height: 56,
                              child: CustomPaint(
                                painter: _OverallRingGaugePainter(
                                  progress: targetFrac * sweep,
                                  color: overallColor,
                                  trackColor: CuPalette.secondaryFill(context),
                                ),
                                child: Center(
                                  child: hideValues
                                      ? Text(
                                          '••',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: overallColor,
                                          ),
                                        )
                                      : stats.overallPercentage == null
                                          ? Icon(
                                              Icons.schedule_rounded,
                                              size: 20,
                                              color: CuPalette.tertiaryLabel(
                                                  context),
                                            )
                                          : CuAnimatedNumber(
                                              value: stats.overallPercentage!,
                                              duration: const Duration(
                                                  milliseconds: 650),
                                              builder: (_, v) => Text(
                                                '${v.round()}%',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: overallColor,
                                                  fontFeatures: const [
                                                    FontFeature
                                                        .tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              hideValues
                                  ? Text(
                                      '•••%',
                                      style: TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.6,
                                        height: 1.05,
                                        color: overallColor,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    )
                                  : stats.overallPercentage == null
                                      ? Text(
                                          'No classes yet',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.35,
                                            height: 1.15,
                                            color: CuPalette.label(context),
                                          ),
                                        )
                                      : CuAnimatedNumber(
                                          value: stats.overallPercentage!,
                                          duration:
                                              const Duration(milliseconds: 650),
                                          builder: (_, v) => Text(
                                            '${v.toStringAsFixed(1)}%',
                                            style: TextStyle(
                                              fontSize: 28,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -0.6,
                                              height: 1.05,
                                              color: overallColor,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                              const SizedBox(height: 3),
                              Text(
                                hideValues
                                    ? 'Classes hidden'
                                    : '${stats.totalEffectiveAttended} / ${stats.totalDelivered} classes',
                                style: CuType.rowSubtitle.copyWith(
                                  color: CuPalette.secondaryLabel(context),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        StatusPill(
                          label: 'Goal ${globalTarget.round()}%',
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    AnimatedBuilder(
                      animation: _revealCtrl,
                      builder: (_, __) {
                        final barT = Curves.easeOutCubic.transform(
                          (_revealCtrl.value / (500 / 650)).clamp(0.0, 1.0),
                        );
                        if (stats.totalDelivered <= 0 && !hideValues) {
                          return CuGoalTickProgressBar(
                            progress: 0.0,
                            goalPercent: globalTarget,
                            color: CuPalette.secondaryLabel(context),
                            height: 7,
                          );
                        }
                        return _ProportionalStatusBar(
                          shortCount: shortBandCount,
                          atGoalCount: atGoalBandCount,
                          safeCount: safeBandCount,
                          pendingCount: pendingBandCount,
                          hideValues: hideValues,
                          revealFactor: barT,
                        );
                      },
                    ),
                    const SizedBox(height: 9),
                    _StatusBandLegend(
                      shortCount: shortBandCount,
                      atGoalCount: atGoalBandCount,
                      safeCount: safeBandCount,
                      pendingCount: pendingBandCount,
                      hideValues: hideValues,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Segmented Filter + Quiet Sort Control (zero overflow at 360dp)
              if (!hasMutedTab)
                Row(
                  children: [
                    Expanded(
                      child: CuSegmentedControl<_AttendanceFilter>(
                        segments: [
                          (
                            _AttendanceFilter.all,
                            'All (${activeSubjects.length})',
                          ),
                          (_AttendanceFilter.short, 'Short ($shortBandCount)'),
                          (_AttendanceFilter.safe, 'Safe ($safeFilterCount)'),
                        ],
                        selected: effectiveFilter,
                        onChanged: (v) => setState(() => _filter = v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    buildSortButton(),
                  ],
                )
              else ...[
                CuSegmentedControl<_AttendanceFilter>(
                  segments: [
                    (_AttendanceFilter.all, 'All (${activeSubjects.length})'),
                    (_AttendanceFilter.short, 'Short ($shortBandCount)'),
                    (_AttendanceFilter.safe, 'Safe ($safeFilterCount)'),
                    (
                      _AttendanceFilter.muted,
                      'Muted (${mutedSubjects.length})',
                    ),
                  ],
                  selected: effectiveFilter,
                  onChanged: (v) => setState(() => _filter = v),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: buildSortButton(),
                ),
              ],
              const SizedBox(height: 8),

              // Urgency-Grouped Inset Lists (or single card when filtered/searched)
              if (sortedFiltered.isEmpty)
                const CuGroupedCard(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('No subjects match this filter.'),
                  ),
                )
              else if (shouldGroup) ...[
                if (shortGroup.isNotEmpty) ...[
                  CuSectionHeader(
                    title: 'Needs Attention · ${shortGroup.length}',
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 7),
                  ),
                  buildGroupList(shortGroup),
                ],
                if (onTrackGroup.isNotEmpty) ...[
                  CuSectionHeader(
                    title: 'On Track · ${onTrackGroup.length}',
                    padding: EdgeInsets.fromLTRB(
                      4,
                      shortGroup.isEmpty ? 6 : 16,
                      4,
                      7,
                    ),
                  ),
                  buildGroupList(onTrackGroup),
                ],
                if (notStartedGroup.isNotEmpty) ...[
                  CuSectionHeader(
                    title: 'Not Started · ${notStartedGroup.length}',
                    padding: EdgeInsets.fromLTRB(
                      4,
                      (shortGroup.isEmpty && onTrackGroup.isEmpty) ? 6 : 16,
                      4,
                      7,
                    ),
                  ),
                  buildGroupList(notStartedGroup),
                ],
              ] else
                buildGroupList(sortedFiltered),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverallRingGaugePainter extends CustomPainter {
  _OverallRingGaugePainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (progress > 0.002) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        math.pi * 2 * progress.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _OverallRingGaugePainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor;
}

class _ProportionalStatusBar extends StatelessWidget {
  const _ProportionalStatusBar({
    required this.shortCount,
    required this.atGoalCount,
    required this.safeCount,
    required this.pendingCount,
    required this.hideValues,
    required this.revealFactor,
  });

  final int shortCount;
  final int atGoalCount;
  final int safeCount;
  final int pendingCount;
  final bool hideValues;
  final double revealFactor;

  @override
  Widget build(BuildContext context) {
    final total = shortCount + atGoalCount + safeCount + pendingCount;
    final track = CuPalette.secondaryFill(context);
    if (hideValues || total <= 0) {
      return Container(
        height: 8,
        width: double.infinity,
        decoration: BoxDecoration(
          color: track,
          borderRadius: BorderRadius.circular(999),
        ),
      );
    }

    final segments = <(int count, Color color)>[
      if (shortCount > 0) (shortCount, CuPalette.red(context)),
      if (atGoalCount > 0) (atGoalCount, CuPalette.orange(context)),
      if (safeCount > 0) (safeCount, CuPalette.green(context)),
      if (pendingCount > 0) (pendingCount, CuPalette.tertiaryLabel(context)),
    ];

    final effReveal = isReducedMotion(context) ? 1.0 : revealFactor.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 8,
        width: double.infinity,
        color: track,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: effReveal,
            child: Row(
              children: [
                for (var i = 0; i < segments.length; i++) ...[
                  Expanded(
                    flex: segments[i].$1,
                    child: Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: segments[i].$2,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  if (i < segments.length - 1) const SizedBox(width: 2),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusBandLegend extends StatelessWidget {
  const _StatusBandLegend({
    required this.shortCount,
    required this.atGoalCount,
    required this.safeCount,
    required this.pendingCount,
    required this.hideValues,
  });

  final int shortCount;
  final int atGoalCount;
  final int safeCount;
  final int pendingCount;
  final bool hideValues;

  @override
  Widget build(BuildContext context) {
    if (hideValues) {
      return Text(
        'Distribution hidden',
        style: TextStyle(
          fontSize: 11.5,
          color: CuPalette.secondaryLabel(context),
        ),
      );
    }

    final items = <(String label, Color color)>[
      if (shortCount > 0) ('$shortCount Short', CuPalette.red(context)),
      if (atGoalCount > 0) ('$atGoalCount At goal', CuPalette.orange(context)),
      if (safeCount > 0) ('$safeCount Safe', CuPalette.green(context)),
      if (pendingCount > 0)
        ('$pendingCount Pending', CuPalette.tertiaryLabel(context)),
    ];

    return Wrap(
      spacing: 11,
      runSpacing: 4,
      children: [
        for (final (label, color) in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: CuPalette.secondaryLabel(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _SubjectRow extends StatelessWidget {
  const _SubjectRow({
    required this.subject,
    required this.goal,
    required this.hasCustomGoal,
    required this.isMuted,
    required this.hideValues,
    required this.revealFactor,
    required this.onTap,
    required this.onLongPress,
  });

  final SubjectAttendance subject;
  final int goal;
  final bool hasCustomGoal;
  final bool isMuted;
  final bool hideValues;
  final double revealFactor;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  String _formatCredits(double cr) {
    final rounded = cr.roundToDouble();
    return (cr - rounded).abs() < 0.05
        ? rounded.toInt().toString()
        : cr.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final hasClasses = subject.delivered > 0;
    final goalDouble = goal.toDouble();
    final band = classifyAttendanceBand(subject, goal);
    final skip = AttendancePredictor.safeToSkip(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goalDouble,
    );
    final need = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goalDouble,
    );

    final Color c;
    final String pillLabel;
    switch (band) {
      case AttendanceBand.notStarted:
        c = CuPalette.secondaryLabel(context);
        pillLabel = 'No classes';
      case AttendanceBand.short:
        c = CuPalette.red(context);
        pillLabel = 'Need $need';
      case AttendanceBand.atGoal:
        c = CuPalette.orange(context);
        pillLabel = 'At goal';
      case AttendanceBand.safe:
        c = CuPalette.green(context);
        pillLabel = 'Skip $skip';
    }

    final typeLabel = switch (subject.type.toUpperCase()) {
      'P' => 'LAB',
      'T' => 'TUT',
      _ => 'LEC',
    };
    final meta = [
      '${subject.effectiveAttended} / ${subject.delivered}',
      typeLabel,
      if (subject.credits > 0) '${_formatCredits(subject.credits)} cr',
      if (hasCustomGoal) 'Goal $goal%',
    ].join(' · ');

    return CuPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Subject Name + bold tabular %
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    subject.subjectName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: CuType.rowTitle.copyWith(
                      color: isMuted
                          ? CuPalette.secondaryLabel(context)
                          : CuPalette.label(context),
                      height: 1.22,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  hideValues
                      ? '••%'
                      : (hasClasses
                          ? '${subject.percentage.toStringAsFixed(1)}%'
                          : '—'),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: hideValues
                        ? CuPalette.secondaryLabel(context)
                        : c,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),

            // Row 2: Metadata + single soft pastel pill
            Row(
              children: [
                Expanded(
                  child: Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CuType.rowSubtitle.copyWith(
                      fontSize: 12.5,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                StatusPill(
                  label: hideValues ? 'Hidden' : pillLabel,
                  color: hideValues ? CuPalette.secondaryLabel(context) : c,
                ),
              ],
            ),
            const SizedBox(height: 7),

            // Row 3: Full-width Goal-Tick Progress Bar
            CuGoalTickProgressBar(
              progress: (!hideValues && hasClasses)
                  ? (subject.percentage / 100.0)
                  : 0.0,
              goalPercent: goalDouble,
              color: (!hideValues && hasClasses)
                  ? c
                  : CuPalette.secondaryFill(context),
              height: 5,
              revealFactor: revealFactor,
            ),
          ],
        ),
      ),
    );
  }
}
