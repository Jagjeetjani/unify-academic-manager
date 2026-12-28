import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';
import '../timetable/class_detail_sheet.dart';
import '../timetable/timetable_helpers.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(
        icon: Icons.school_outlined,
        title: 'No data',
        subtitle: '',
      );
    }

    final ctrl = ref.read(appControllerProvider.notifier);
    final prefs = state.preferences;
    final isDark = CuPalette.isDark(context);
    final target = prefs.targetAttendance;
    final hideValues = prefs.hideCgpa;
    final use24Hour = prefs.use24HourTime;

    final now = DateTime.now();
    final dateKicker = DateFormat('EEEE, MMM d').format(now).toUpperCase();
    final todayKey = _dayShort[now.weekday - 1];
    final todayRaw = snap.timetable
        .where((s) => s.dayOfWeek == todayKey)
        .toList()
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    final todayMerged = mergeConsecutiveSlots(todayRaw);
    final nowMins = now.hour * 60 + now.minute;
    final activeSlot = todayMerged.where((s) => s.endMinutes > nowMins).firstOrNull;
    final isLive = activeSlot != null && activeSlot.startMinutes <= nowMins;

    final nextDayPreview = activeSlot == null
        ? _findNextScheduledSlot(snap.timetable, now)
        : null;

    final stats = computeOverallAttendance(
      subjects: snap.attendance,
      hiddenCodes: prefs.hiddenSubjectCodes,
      targetPercent: target,
      subjectGoals: prefs.subjectGoals,
    );
    final shortSorted = [...stats.shortSubjects]
      ..sort((a, b) => a.percentage.compareTo(b.percentage));

    final overallColor = stats.overallPercentage == null
        ? CuPalette.secondaryLabel(context)
        : CuPalette.attendanceColor(
            stats.overallPercentage!,
            target,
            dark: isDark,
          );
    final recentNotices = snap.notices.take(3).toList();
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

    final heroAtt = activeSlot != null
        ? matchAttendanceForSlot(activeSlot.primary, snap.attendance)
        : null;
    final heroGoal = heroAtt != null
        ? effectiveGoalPercentForSubject(prefs, heroAtt.subjectCode)
        : target;
    final heroRailColor = activeSlot == null
        ? CuPalette.green(context)
        : (isLive ? CuPalette.red(context) : CuPalette.blue(context));

    final isSyncedOk = !state.isSyncing &&
        state.errorMessage == null &&
        state.syncWarnings.isEmpty;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: ctrl.refreshSnapshot,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
            children: [
              // Apple Health-style header: date kicker + Summary + 3 System Blue icons
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateKicker,
                          style: CuType.kicker.copyWith(
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Summary',
                          style: CuType.largeTitle.copyWith(
                            color: CuPalette.label(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Sync',
                    onPressed: state.isSyncing ? null : ctrl.refreshSnapshot,
                    icon: state.isSyncing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                Icons.refresh_rounded,
                                color: CuPalette.blue(context),
                              ),
                              if (isSyncedOk)
                                Positioned(
                                  right: -1,
                                  top: -1,
                                  child: Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: CuPalette.green(context),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Theme.of(context)
                                            .scaffoldBackgroundColor,
                                        width: 1.2,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: hideValues ? 'Show values' : 'Hide values',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      ctrl.updatePreferences(
                        prefs.copyWith(hideCgpa: !hideValues),
                      );
                    },
                    icon: Icon(
                      hideValues
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: CuPalette.blue(context),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Digital ID',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      context.push('/profile');
                    },
                    icon: Icon(
                      Icons.badge_outlined,
                      color: CuPalette.blue(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (state.isDemoMode) ...[
                CuGroupedCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 9,
                  ),
                  color: CuPalette.blue(context)
                      .withValues(alpha: isDark ? 0.18 : 0.10),
                  borderColor: Colors.transparent,
                  radius: 12,
                  onTap: () => context.push('/login'),
                  child: Row(
                    children: [
                      Icon(
                        Icons.science_outlined,
                        size: 15,
                        color: CuPalette.blue(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Demo Mode · Sign in to CUIMS',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.blue(context),
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: CuPalette.blue(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // UP NEXT / LIVE NOW Hero Card with 3dp left accent rail
              CuGroupedCard(
                padding: EdgeInsets.zero,
                onTap: () {
                  if (activeSlot == null) {
                    context.go('/timetable');
                    return;
                  }
                  showClassDetailSheet(
                    context,
                    slot: activeSlot,
                    attendance: heroAtt,
                    targetPercent: heroGoal,
                    use24Hour: use24Hour,
                    initialNote: prefs.classNotes[activeSlot.noteKey] ?? '',
                    onSaveNote: (text) {
                      final nextNotes = Map<String, String>.from(prefs.classNotes);
                      if (text.isEmpty) {
                        nextNotes.remove(activeSlot.noteKey);
                      } else {
                        nextNotes[activeSlot.noteKey] = text;
                      }
                      ctrl.updatePreferences(
                        prefs.copyWith(classNotes: nextNotes),
                      );
                    },
                  );
                },
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 3.0, color: heroRailColor),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          activeSlot == null
                                              ? 'TODAY'
                                              : (isLive ? 'LIVE NOW' : 'UP NEXT'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: CuType.kicker.copyWith(
                                            color: activeSlot == null
                                                ? CuPalette.secondaryLabel(context)
                                                : heroRailColor,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        StatusPill(
                                          label: activeSlot == null
                                              ? (todayRaw.isEmpty ? 'FREE' : 'DONE')
                                              : (isLive
                                                  ? '${_fmtDiff(activeSlot.endMinutes - nowMins)} left'
                                                  : 'IN ${_fmtDiffUpper(activeSlot.startMinutes - nowMins)}'),
                                          color: heroRailColor,
                                        ),
                                      ],
                                    ),
                                    if (heroAtt != null && heroAtt.delivered > 0)
                                      StatusPill(
                                        label: hideValues
                                            ? '••%'
                                            : '${heroAtt.percentage.round()}%',
                                        color: hideValues
                                            ? CuPalette.secondaryLabel(context)
                                            : CuPalette.attendanceColor(
                                                heroAtt.percentage,
                                                heroGoal,
                                                dark: isDark,
                                              ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (activeSlot == null) ...[
                                Text(
                                  todayRaw.isEmpty
                                      ? 'No classes scheduled today'
                                      : 'All done for today',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: CuPalette.label(context),
                                  ),
                                ),
                                if (nextDayPreview != null) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Next: ${nextDayPreview.dayOfWeek} · ${formatClassTime(nextDayPreview.startTime, use24Hour: use24Hour)} · ${nextDayPreview.subjectName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: CuPalette.secondaryLabel(context),
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ] else ...[
                                Text(
                                  activeSlot.subjectName,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    height: 1.2,
                                    color: CuPalette.label(context),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    formatTimeRange(
                                      activeSlot.startTime,
                                      activeSlot.endTime,
                                      use24Hour: use24Hour,
                                    ),
                                    formatRoomLabel(activeSlot.room),
                                    if (activeSlot.isMerged)
                                      '${activeSlot.slotCount} slots',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: CuPalette.secondaryLabel(context),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (isLive) ...[
                                  const SizedBox(height: 10),
                                  CuSlimProgressBar(
                                    progress: ((nowMins - activeSlot.startMinutes) /
                                            (activeSlot.endMinutes -
                                                    activeSlot.startMinutes)
                                                .clamp(1, 300))
                                        .clamp(0.0, 1.0),
                                    color: CuPalette.red(context),
                                    height: 4.5,
                                  ),
                                ],
                              ],
                              const SizedBox(height: 10),
                              Divider(
                                height: 0.6,
                                thickness: 0.6,
                                color: CuPalette.separator(context),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                todayRaw.isEmpty
                                    ? 'Today · 0 classes'
                                    : 'Today · ${todayRaw.length} class${todayRaw.length == 1 ? '' : 'es'} · Ends ${formatClassTime(todayRaw.last.endTime, use24Hour: use24Hour)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Full-Width ATTENDANCE Standing Card (strictly NO CGPA/SGPA on Summary)
              CuGroupedCard(
                padding: const EdgeInsets.all(15),
                onTap: () => context.go('/attendance'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Text(
                            'ATTENDANCE',
                            style: CuType.kicker.copyWith(
                              color: CuPalette.secondaryLabel(context),
                            ),
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              StatusPill(
                                label: !stats.hasClasses
                                    ? 'No classes'
                                    : (stats.isOnTrack
                                        ? 'All safe'
                                        : '${shortSorted.length} short'),
                                color: !stats.hasClasses
                                    ? CuPalette.secondaryLabel(context)
                                    : (stats.isOnTrack
                                        ? CuPalette.green(context)
                                        : CuPalette.orange(context)),
                              ),
                              StatusPill(
                                label: 'Goal ${target.round()}%',
                                color: CuPalette.secondaryLabel(context),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: [
                        Text(
                          hideValues
                              ? '•••%'
                              : (stats.overallPercentage == null
                                  ? '—'
                                  : '${stats.overallPercentage!.toStringAsFixed(1)}%'),
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            height: 1.05,
                            color: hideValues
                                ? CuPalette.secondaryLabel(context)
                                : CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            hideValues
                                ? 'Hidden'
                                : '${stats.totalEffectiveAttended} / ${stats.totalDelivered} classes',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    CuGoalTickProgressBar(
                      progress: hideValues || stats.overallPercentage == null
                          ? 0.0
                          : (stats.overallPercentage! / 100.0).clamp(0.0, 1.0),
                      goalPercent: target,
                      color: hideValues
                          ? CuPalette.secondaryLabel(context)
                          : overallColor,
                      height: 6.0,
                    ),
                  ],
                ),
              ),

              // ATTENTION NEEDED Section (omitted cleanly when zero short subjects)
              if (shortSorted.isNotEmpty) ...[
                CuSectionHeader(
                  title: 'Attention Needed',
                  padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
                  trailing: shortSorted.length > 4
                      ? TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          onPressed: () => context.go('/attendance'),
                          child: Text(
                            'View all ${shortSorted.length}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        )
                      : null,
                ),
                CuInsetGroupedList(
                  dividerIndent: 14,
                  children: [
                    for (final s in shortSorted.take(4))
                      _AttentionRow(
                        subject: s,
                        goalPercent: effectiveGoalPercentForSubject(
                          prefs,
                          s.subjectCode,
                        ),
                        hideValues: hideValues,
                        onTap: () => context.push(
                          '/attendance/${Uri.encodeComponent(s.subjectCode)}',
                        ),
                      ),
                  ],
                ),
              ],

              // RECENT NOTICES Section (when notices exist in local store)
              if (recentNotices.isNotEmpty) ...[
                CuSectionHeader(
                  title: 'Recent Notices',
                  padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
                  trailing: TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: () => context.push('/notices'),
                    child: const Text('See all', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
                CuInsetGroupedList(
                  dividerIndent: 14,
                  children: [
                    for (final n in recentNotices)
                      InkWell(
                        onTap: () => context.push('/notices'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      n.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: CuType.rowTitle.copyWith(
                                        fontSize: 14.2,
                                        color: CuPalette.label(context),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        if (n.category.trim().isNotEmpty)
                                          n.category.trim(),
                                        if (n.date.trim().isNotEmpty)
                                          n.date.trim(),
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: CuPalette.secondaryLabel(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: CuPalette.tertiaryLabel(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _fmtDiff(int m) => m < 60 ? '${m}m' : '${m ~/ 60}h ${m % 60}m';

  static String _fmtDiffUpper(int m) =>
      m < 60 ? '$m MIN' : '${m ~/ 60}H ${m % 60}M';

  static TimetableSlot? _findNextScheduledSlot(
    List<TimetableSlot> timetable,
    DateTime now,
  ) {
    if (timetable.isEmpty) return null;
    for (var offset = 1; offset <= 7; offset++) {
      final dt = now.add(Duration(days: offset));
      final key = _dayShort[dt.weekday - 1];
      final slots = timetable.where((s) => s.dayOfWeek == key).toList()
        ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
      if (slots.isNotEmpty) return slots.first;
    }
    return null;
  }
}

class _AttentionRow extends StatelessWidget {
  const _AttentionRow({
    required this.subject,
    required this.goalPercent,
    required this.hideValues,
    required this.onTap,
  });

  final SubjectAttendance subject;
  final double goalPercent;
  final bool hideValues;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final need = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goalPercent,
    );
    final red = CuPalette.red(context);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Text(
                subject.subjectName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: CuType.rowTitle.copyWith(
                  fontSize: 14.5,
                  color: CuPalette.label(context),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              hideValues ? '••%' : '${subject.percentage.toStringAsFixed(1)}%',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: hideValues ? CuPalette.secondaryLabel(context) : red,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            StatusPill(
              label: hideValues ? 'Short' : 'Need $need',
              color: red,
            ),
          ],
        ),
      ),
    );
  }
}
