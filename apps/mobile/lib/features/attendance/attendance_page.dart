import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';
import 'widgets/goal_picker_sheet.dart';

enum _AttendanceFilter { all, short, safe, muted }

class AttendancePage extends ConsumerStatefulWidget {
  const AttendancePage({super.key});

  @override
  ConsumerState<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends ConsumerState<AttendancePage> {
  String _query = '';
  _AttendanceFilter _filter = _AttendanceFilter.all;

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
                      icon: Icons.calculate_outlined,
                      color: CuPalette.blue(ctx),
                    ),
                    title: Text(
                      'Open Simulator',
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
                        onSelected: (g) => _setSubjectGoal(prefs, s.subjectCode, g),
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

    final effectiveFilter = (_filter == _AttendanceFilter.muted &&
            mutedSubjects.isEmpty)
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

    final shortCount = activeSubjects.where((s) {
      final g = effectiveGoalPercentForSubject(prefs, s.subjectCode);
      return s.delivered > 0 && s.percentage < g;
    }).length;
    final safeCount = activeSubjects.where((s) {
      final g = effectiveGoalPercentForSubject(prefs, s.subjectCode);
      return s.delivered > 0 && s.percentage >= g;
    }).length;

    final items = snap.attendance.where((s) {
      final isMuted = hidden.contains(s.subjectCode);
      final g = effectiveGoalPercentForSubject(prefs, s.subjectCode);
      if (effectiveFilter == _AttendanceFilter.muted) {
        if (!isMuted) return false;
      } else {
        if (isMuted) return false;
        if (effectiveFilter == _AttendanceFilter.short &&
            !(s.delivered > 0 && s.percentage < g)) {
          return false;
        }
        if (effectiveFilter == _AttendanceFilter.safe &&
            !(s.delivered > 0 && s.percentage >= g)) {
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

    switch (prefs.attendanceSort) {
      case 'highest':
        items.sort((a, b) => b.percentage.compareTo(a.percentage));
      case 'short':
        items.sort((a, b) {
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
          final needCmp = needB.compareTo(needA);
          if (needCmp != 0) return needCmp;
          return a.percentage.compareTo(b.percentage);
        });
      case 'alpha':
        items.sort((a, b) => a.subjectName.compareTo(b.subjectName));
      default:
        items.sort((a, b) => a.percentage.compareTo(b.percentage));
    }

    final bottomPad =
        kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () =>
              ref.read(appControllerProvider.notifier).refreshAttendance(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
            children: [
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
                  IconButton(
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
                      Icons.sort_rounded,
                      color: CuPalette.blue(context),
                    ),
                    onSelected: (v) {
                      ref.read(appControllerProvider.notifier).updatePreferences(
                            prefs.copyWith(attendanceSort: v),
                          );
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
              const SizedBox(height: 12),

              // Overall Summary Card with Goal-Tick Progress Bar
              CuGroupedCard(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hideValues
                                    ? '•••%'
                                    : (stats.overallPercentage == null
                                        ? '—'
                                        : '${stats.overallPercentage!.toStringAsFixed(1)}%'),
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
                              const SizedBox(height: 4),
                              Text(
                                hideValues
                                    ? 'Overall · classes hidden'
                                    : 'Overall · ${stats.totalEffectiveAttended} / ${stats.totalDelivered} classes',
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
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            StatusPill(
                              label: !stats.hasClasses
                                  ? 'No classes'
                                  : (stats.isOnTrack
                                      ? 'All safe'
                                      : '${stats.shortSubjects.length} short'),
                              color: !stats.hasClasses
                                  ? CuPalette.secondaryLabel(context)
                                  : (stats.isOnTrack
                                      ? CuPalette.green(context)
                                      : CuPalette.orange(context)),
                            ),
                            const SizedBox(height: 5),
                            StatusPill(
                              label: 'Goal ${globalTarget.round()}%',
                              color: CuPalette.secondaryLabel(context),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    CuGoalTickProgressBar(
                      progress: hideValues
                          ? 0.0
                          : (stats.overallPercentage ?? 0) / 100.0,
                      goalPercent: globalTarget,
                      color: hideValues
                          ? CuPalette.secondaryFill(context)
                          : overallColor,
                      height: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Search
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search subjects',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),

              // Segmented filter (Muted only when >= 1 subject is muted)
              CuSegmentedControl<_AttendanceFilter>(
                segments: [
                  (_AttendanceFilter.all, 'All (${activeSubjects.length})'),
                  (_AttendanceFilter.short, 'Short ($shortCount)'),
                  (_AttendanceFilter.safe, 'Safe ($safeCount)'),
                  if (mutedSubjects.isNotEmpty)
                    (_AttendanceFilter.muted, 'Muted (${mutedSubjects.length})'),
                ],
                selected: effectiveFilter,
                onChanged: (v) => setState(() => _filter = v),
              ),
              const SizedBox(height: 6),

              // Quiet right-aligned sort selector
              Align(
                alignment: Alignment.centerRight,
                child: PopupMenuButton<String>(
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 5,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _sortLabel(prefs.attendanceSort),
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
                ),
              ),
              const SizedBox(height: 4),

              // Unified Inset Grouped Subject List (zero per-row eye icons)
              if (items.isEmpty)
                const CuGroupedCard(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('No subjects match this filter.'),
                  ),
                )
              else
                CuInsetGroupedList(
                  dividerIndent: 16,
                  children: [
                    for (final s in items)
                      _SubjectRow(
                        subject: s,
                        goal: effectiveGoalPercentForSubject(
                          prefs,
                          s.subjectCode,
                        ),
                        hasCustomGoal:
                            hasCustomSubjectGoal(prefs, s.subjectCode),
                        isMuted: hidden.contains(s.subjectCode),
                        hideValues: hideValues,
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
                ),
            ],
          ),
        ),
      ),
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
    required this.onTap,
    required this.onLongPress,
  });

  final SubjectAttendance subject;
  final double goal;
  final bool hasCustomGoal;
  final bool isMuted;
  final bool hideValues;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final hasClasses = subject.delivered > 0;
    final skip = AttendancePredictor.safeToSkip(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goal,
    );
    final need = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goal,
    );
    final Color c;
    final String pillLabel;
    if (!hasClasses) {
      c = CuPalette.secondaryLabel(context);
      pillLabel = 'No classes';
    } else if (subject.percentage < goal) {
      c = CuPalette.red(context);
      pillLabel = 'Need $need';
    } else if (skip == 0) {
      c = CuPalette.orange(context);
      pillLabel = 'At goal';
    } else {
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
      if (hasCustomGoal) 'Goal ${goal.round()}%',
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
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
                      color: isMuted
                          ? CuPalette.secondaryLabel(context)
                          : CuPalette.label(context),
                      height: 1.22,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CuType.rowSubtitle.copyWith(
                      fontSize: 12.5,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  CuGoalTickProgressBar(
                    progress: (!hideValues && hasClasses)
                        ? (subject.percentage / 100.0)
                        : 0.0,
                    goalPercent: goal,
                    color: (!hideValues && hasClasses)
                        ? c
                        : CuPalette.secondaryFill(context),
                    height: 6,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  hideValues
                      ? '••%'
                      : (hasClasses
                          ? '${subject.percentage.toStringAsFixed(1)}%'
                          : '—'),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: hideValues ? CuPalette.secondaryLabel(context) : c,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                StatusPill(
                  label: hideValues ? 'Hidden' : pillLabel,
                  color: hideValues ? CuPalette.secondaryLabel(context) : c,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
