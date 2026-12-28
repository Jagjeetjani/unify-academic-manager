import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';

enum _AttendanceFilter { all, short, safe }

class AttendancePage extends ConsumerStatefulWidget {
  const AttendancePage({super.key});

  @override
  ConsumerState<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends ConsumerState<AttendancePage> {
  String _query = '';
  bool _showHidden = false;
  _AttendanceFilter _filter = _AttendanceFilter.all;

  void _showSubjectActions(
    BuildContext context,
    SubjectAttendance s,
    bool isMuted,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.bar_chart_rounded,
                color: CuPalette.blue(ctx),
              ),
              title: Text(
                'Open report',
                style: CuType.rowTitle.copyWith(fontSize: 15.5),
              ),
              onTap: () {
                Navigator.pop(ctx);
                context.push('/attendance/${s.subjectCode}');
              },
            ),
            ListTile(
              leading: Icon(
                isMuted
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: CuPalette.orange(ctx),
              ),
              title: Text(
                isMuted ? 'Unhide subject' : 'Mute subject',
                style: CuType.rowTitle.copyWith(fontSize: 15.5),
              ),
              subtitle: Text(s.subjectName, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () {
                Navigator.pop(ctx);
                ref
                    .read(appControllerProvider.notifier)
                    .toggleHideSubject(s.subjectCode);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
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
    final target = state.preferences.targetAttendance;
    final hidden = state.preferences.hiddenSubjectCodes;
    final stats = computeOverallAttendance(
      subjects: snap.attendance,
      hiddenCodes: hidden,
      targetPercent: target,
    );
    final overallColor = stats.overallPercentage == null
        ? CuPalette.secondaryLabel(context)
        : CuPalette.attendanceColor(
            stats.overallPercentage!,
            target,
            dark: isDark,
          );

    final items = snap.attendance.where((s) {
      if (!_showHidden && hidden.contains(s.subjectCode)) return false;
      if (_filter == _AttendanceFilter.short &&
          !(s.delivered > 0 && s.percentage < target)) {
        return false;
      }
      if (_filter == _AttendanceFilter.safe &&
          !(s.delivered > 0 && s.percentage >= target)) {
        return false;
      }
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        return s.subjectName.toLowerCase().contains(q) ||
            s.subjectCode.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    switch (state.preferences.attendanceSort) {
      case 'highest':
        items.sort((a, b) => b.percentage.compareTo(a.percentage));
      case 'alpha':
        items.sort((a, b) => a.subjectName.compareTo(b.subjectName));
      default:
        items.sort((a, b) => a.percentage.compareTo(b.percentage));
    }

    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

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
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      color: CuPalette.blue(context),
                    ),
                    onSelected: (v) {
                      if (v == 'hidden') {
                        setState(() => _showHidden = !_showHidden);
                      } else {
                        ref
                            .read(appControllerProvider.notifier)
                            .updatePreferences(
                              state.preferences.copyWith(attendanceSort: v),
                            );
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'lowest',
                        child: Text('Lowest first'),
                      ),
                      const PopupMenuItem(
                        value: 'highest',
                        child: Text('Highest first'),
                      ),
                      const PopupMenuItem(value: 'alpha', child: Text('A–Z')),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'hidden',
                        child: Text(
                          _showHidden
                              ? 'Hide muted'
                              : 'Show muted (${hidden.length})',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Compact summary card
              CuGroupedCard(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          stats.overallPercentage == null
                              ? '—'
                              : '${stats.overallPercentage!.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            color: overallColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const Spacer(),
                        StatusPill(
                          label: !stats.hasClasses
                              ? 'No classes'
                              : (stats.isOnTrack
                                  ? 'On track'
                                  : '${stats.shortSubjects.length} short'),
                          color: overallColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Overall · ${stats.totalEffectiveAttended}/${stats.totalDelivered} classes',
                            style: CuType.rowSubtitle.copyWith(
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        Text(
                          'Goal ${target.toInt()}%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.secondaryLabel(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    CuSlimProgressBar(
                      progress: (stats.overallPercentage ?? 0) / 100.0,
                      color: overallColor,
                      height: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Search & segmented filter
              TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search subjects',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              CuSegmentedControl<_AttendanceFilter>(
                segments: const [
                  (_AttendanceFilter.all, 'All'),
                  (_AttendanceFilter.short, 'Short'),
                  (_AttendanceFilter.safe, 'Safe'),
                ],
                selected: _filter,
                onChanged: (v) => setState(() => _filter = v),
              ),
              const SizedBox(height: 12),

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
                        target: target,
                        isMuted: hidden.contains(s.subjectCode),
                        onTap: () => context.push('/attendance/${s.subjectCode}'),
                        onLongPress: () => _showSubjectActions(
                          context,
                          s,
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
    required this.target,
    required this.isMuted,
    required this.onTap,
    required this.onLongPress,
  });

  final SubjectAttendance subject;
  final double target;
  final bool isMuted;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final hasClasses = subject.delivered > 0;
    final skip = AttendancePredictor.safeToSkip(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: target,
    );
    final need = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: target,
    );
    final Color c;
    final String pillLabel;
    if (!hasClasses) {
      c = CuPalette.secondaryLabel(context);
      pillLabel = 'No classes';
    } else if (subject.percentage < target) {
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

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    subject.subjectName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CuType.rowTitle.copyWith(
                      color: isMuted
                          ? CuPalette.secondaryLabel(context)
                          : CuPalette.label(context),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  hasClasses ? '${subject.percentage.toStringAsFixed(0)}%' : '—',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: c,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: CuPalette.tertiaryLabel(context),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${subject.effectiveAttended}/${subject.delivered} classes · $typeLabel'
                    '${isMuted ? ' · Muted' : ''}',
                    style: CuType.rowSubtitle.copyWith(
                      fontSize: 12.5,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                StatusPill(label: pillLabel, color: c),
              ],
            ),
            const SizedBox(height: 8),
            CuSlimProgressBar(
              progress: hasClasses ? (subject.percentage / 100.0) : 0.0,
              color: hasClasses
                  ? c
                  : CuPalette.secondaryFill(context),
              height: 5,
            ),
          ],
        ),
      ),
    );
  }
}
