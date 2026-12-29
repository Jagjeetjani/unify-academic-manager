import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../mess/mess_pass_sheet.dart';
import '../mess/weekly_mess_menu_sheet.dart';
import '../shell/main_shell.dart';
import '../timetable/class_detail_sheet.dart';
import '../timetable/timetable_helpers.dart';
import 'home_context_resolver.dart';
import 'home_entrance.dart';
import 'sync_diff_engine.dart';

/// Adaptive, time-aware `Home` tab (strictly zero CGPA/SGPA and zero overall attendance %).
class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage>
    with SingleTickerProviderStateMixin {
  Timer? _tickTimer;
  late final PageController _heroController = PageController();
  int _heroPage = 0;
  AnimationController? _entranceCtrl;
  int _playedEntranceSeq = 0;

  @override
  void initState() {
    super.initState();
    _tickTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = isReducedMotion(context);
    final seq = ref.read(homeEntranceSeqProvider);
    if (reduced) {
      _entranceCtrl?.value = 1.0;
      _playedEntranceSeq = seq;
    } else if (_entranceCtrl == null) {
      _entranceCtrl = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: kHomeEntranceMs.round()),
        value: seq > 0 && _playedEntranceSeq != seq ? 0.0 : 1.0,
      );
      if (seq > 0 && _playedEntranceSeq != seq) {
        _playedEntranceSeq = seq;
        _entranceCtrl!.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _heroController.dispose();
    _entranceCtrl?.dispose();
    super.dispose();
  }

  Widget _entranceWrap({
    required Animation<double> anim,
    required bool reduced,
    required double startMs,
    required double endMs,
    double offsetY = 0.0,
    double scaleFrom = 1.0,
    Curve curve = kUnifyGlideCurve,
    required Widget child,
  }) {
    if (reduced) return child;
    return AnimatedBuilder(
      animation: anim,
      child: child,
      builder: (_, c) {
        final master = anim.value;
        final glide = master >= 0.999
            ? 1.0
            : entranceBeat(master, startMs, endMs, curve: curve);
        return Opacity(
          opacity: glide.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1.0 - glide) * offsetY),
            child: scaleFrom == 1.0
                ? c
                : Transform.scale(
                    scale: scaleFrom + (1.0 - scaleFrom) * glide,
                    child: c,
                  ),
          ),
        );
      },
    );
  }

  Color _toneColor(BuildContext context, HomeAccentTone tone) => switch (tone) {
        HomeAccentTone.red => CuPalette.red(context),
        HomeAccentTone.blue => CuPalette.blue(context),
        HomeAccentTone.orange => CuPalette.orange(context),
        HomeAccentTone.green => CuPalette.green(context),
        HomeAccentTone.indigo => CuPalette.indigoColor(context),
        HomeAccentTone.neutral => CuPalette.secondaryLabel(context),
      };

  Color _changeDotColor(BuildContext context, SyncChangeKind kind) =>
      switch (kind) {
        SyncChangeKind.attendanceAbsent => CuPalette.red(context),
        SyncChangeKind.attendancePresent => CuPalette.green(context),
        SyncChangeKind.attendanceLeave => CuPalette.blue(context),
        SyncChangeKind.marksPosted => CuPalette.blue(context),
        SyncChangeKind.leaveUpdated => CuPalette.orange(context),
        SyncChangeKind.datesheetUpdated => CuPalette.indigoColor(context),
      };

  void _openClassSheet(
    BuildContext context,
    MergedTimetableSlot slot,
    List<SubjectAttendance> attendance,
    AppPreferences prefs,
    AppController ctrl,
  ) {
    final att = matchAttendanceForSlot(slot.primary, attendance);
    final goal = att != null
        ? effectiveGoalPercentForSubject(prefs, att.subjectCode)
        : prefs.targetAttendance;
    showClassDetailSheet(
      context,
      slot: slot,
      attendance: att,
      targetPercent: goal,
      use24Hour: prefs.use24HourTime,
      initialNote: prefs.classNotes[slot.noteKey] ?? '',
      onSaveNote: (text) {
        final nextNotes = Map<String, String>.from(prefs.classNotes);
        if (text.isEmpty) {
          nextNotes.remove(slot.noteKey);
        } else {
          nextNotes[slot.noteKey] = text;
        }
        ctrl.updatePreferences(prefs.copyWith(classNotes: nextNotes));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(
        icon: Icons.home_outlined,
        title: 'No data',
        subtitle: '',
      );
    }

    final ctrl = ref.read(appControllerProvider.notifier);
    final prefs = state.preferences;
    final isDark = CuPalette.isDark(context);
    final hideValues = prefs.hideCgpa;
    final use24Hour = prefs.use24HourTime;
    final now = DateTime.now();

    final hasHostelMess = !prefs.isDayScholar &&
        (prefs.stayMode == 'boys' ||
            prefs.stayMode == 'girls' ||
            snap.hostel?.isAllocated == true ||
            (snap.hostel?.messName.trim().isNotEmpty ?? false));
    final heroCards = HomeContextResolver.resolve(
      now: now,
      timetableEntries: snap.timetable,
      attendanceSubjects: snap.attendance,
      datesheetEntries: snap.dateSheet,
      prefs: prefs,
      hasHostelMess: hasHostelMess,
      messMenu: state.messMenu,
      importantMessages: state.resolvedImportantMessages,
    );
    final safePage = _heroPage.clamp(0, (heroCards.length - 1).clamp(0, 10));

    final shortTodayCodes = HomeContextResolver.todayShortSubjectCodes(
      now: now,
      timetableEntries: snap.timetable,
      attendanceSubjects: snap.attendance,
      prefs: prefs,
    );
    final shortSubjects = snap.attendance
        .where((a) {
          if (prefs.hiddenSubjectCodes.contains(a.subjectCode)) return false;
          if (a.delivered <= 0) return false;
          final goal = effectiveGoalPercentForSubject(prefs, a.subjectCode);
          return a.percentage < goal;
        })
        .toList()
      ..sort((a, b) => a.percentage.compareTo(b.percentage));

    final storedChanges = SyncDiffEngine.decode(prefs.lastSyncChangesJson);
    final changes = storedChanges.isNotEmpty
        ? storedChanges.take(3).toList()
        : (state.isDemoMode
            ? SyncDiffEngine.demoChanges(now).take(3).toList()
            : const <SyncChangeItem>[]);
    final sinceDt = DateTime.tryParse(prefs.lastSyncChangesAtIso) ??
        (changes.isNotEmpty
            ? DateTime.tryParse(changes.first.createdAtIso)
            : null);
    final sinceLabel = sinceDt != null
        ? 'Since ${formatClassTime('${sinceDt.hour * 60 + sinceDt.minute}', use24Hour: use24Hour)}'
        : null;

    final isSyncedOk = !state.isSyncing &&
        state.errorMessage == null &&
        state.syncWarnings.isEmpty;
    final syncLabel = state.isSyncing ? 'SYNCING' : 'SYNCED';
    final dateKicker =
        '${DateFormat('EEEE, MMM d').format(now).toUpperCase()} · $syncLabel';
    final unreadNotices = state.unreadNoticesCount;
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;
    final reduced = isReducedMotion(context);
    ref.listen<int>(homeEntranceSeqProvider, (prev, next) {
      if (next <= 0 || next == _playedEntranceSeq) return;
      _playedEntranceSeq = next;
      if (reduced || _entranceCtrl == null) {
        _entranceCtrl?.value = 1.0;
      } else {
        _entranceCtrl!.forward(from: 0.0);
      }
    });
    final entranceAnim =
        _entranceCtrl ?? const AlwaysStoppedAnimation<double>(1.0);

    Widget wrapTile(int row, int col, Widget tile) {
      // Beat 2 (0.08..0.72 -> 34..302ms): critically damped Style A diagonal ripple
      final delay = (row + col) * 18.0;
      return _entranceWrap(
        anim: entranceAnim,
        reduced: reduced,
        startMs: 34.0 + delay,
        endMs: 230.0 + delay,
        offsetY: 10.0,
        scaleFrom: 0.95,
        child: RepaintBoundary(child: tile),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: ctrl.refreshSnapshot,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
            children: [
              // Beat 1 (0.00..0.48) — Header settles downward (-4dp -> 0, fade)
              _entranceWrap(
                anim: entranceAnim,
                reduced: reduced,
                startMs: 0,
                endMs: 185,
                offsetY: -4.0,
                child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateKicker,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: CuType.kicker.copyWith(
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Home',
                          style: CuType.largeTitle.copyWith(
                            color: CuPalette.label(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  CuAnimatedRefreshButton(
                    tooltip: 'Sync',
                    size: 22,
                    isLoading: state.isSyncing || state.activeSections.isNotEmpty,
                    completedSeq: state.sectionCompletedSeq.values
                        .fold<int>(0, (a, b) => a + b),
                    showStatusDot: isSyncedOk,
                    onPressed: state.isSyncing ? null : ctrl.refreshSnapshot,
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
                ],
                ),
              ),
              const SizedBox(height: 12),

              if (state.isDemoMode) ...[
                _entranceWrap(
                  anim: entranceAnim,
                  reduced: reduced,
                  startMs: 25,
                  endMs: 205,
                  offsetY: 10.0,
                  scaleFrom: 0.98,
                  child: CuGroupedCard(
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
                ),
                const SizedBox(height: 12),
              ],

              // Beat 1 (0.00..0.48) — Hero Card glides up (+12dp -> 0, scale 0.98 -> 1.0, fade)
              _entranceWrap(
                anim: entranceAnim,
                reduced: reduced,
                startMs: 16,
                endMs: 202,
                offsetY: 12.0,
                scaleFrom: 0.98,
                child: RepaintBoundary(
                  child: heroCards.length == 1
                    ? _HeroContextCard(
                        data: heroCards.first,
                        hideValues: hideValues,
                        preferredStayMode: prefs.stayMode,
                        toneColor: _toneColor(context, heroCards.first.accentTone),
                        rightToneColor:
                            _toneColor(context, heroCards.first.rightBadgeTone),
                        dockedToneColor: heroCards.first.dockedStrip != null
                            ? _toneColor(
                                context,
                                heroCards.first.dockedStrip!.attendanceTone,
                              )
                            : CuPalette.secondaryLabel(context),
                        onTapCard: () => _handleHeroTap(
                          context,
                          heroCards.first,
                          snap.attendance,
                          prefs,
                          ctrl,
                        ),
                        onTapDocked: () => _handleDockedTap(
                          context,
                          heroCards.first.dockedStrip,
                          snap.attendance,
                          prefs,
                          ctrl,
                        ),
                        onTapQr: () => showMessPassSheet(context),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedSize(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              height: _estimateHeroHeight(heroCards[safePage]),
                              child: PageView.builder(
                                controller: _heroController,
                                itemCount: heroCards.length,
                                onPageChanged: (i) => setState(() => _heroPage = i),
                                itemBuilder: (_, i) {
                                  final card = heroCards[i];
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 2),
                                    child: _HeroContextCard(
                                      data: card,
                                      hideValues: hideValues,
                                      preferredStayMode: prefs.stayMode,
                                      toneColor: _toneColor(context, card.accentTone),
                                      rightToneColor: _toneColor(
                                          context, card.rightBadgeTone),
                                      dockedToneColor: card.dockedStrip != null
                                          ? _toneColor(
                                              context,
                                              card.dockedStrip!.attendanceTone,
                                            )
                                          : CuPalette.secondaryLabel(context),
                                      onTapCard: () => _handleHeroTap(
                                        context,
                                        card,
                                        snap.attendance,
                                        prefs,
                                        ctrl,
                                      ),
                                      onTapDocked: () => _handleDockedTap(
                                        context,
                                        card.dockedStrip,
                                        snap.attendance,
                                        prefs,
                                        ctrl,
                                      ),
                                      onTapQr: () => showMessPassSheet(context),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (var i = 0; i < heroCards.length; i++)
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  margin: const EdgeInsets.symmetric(horizontal: 3),
                                  width: i == safePage ? 14 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: i == safePage
                                        ? CuPalette.blue(context)
                                        : CuPalette.secondaryFill(context),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                ),
              ),
              const SizedBox(height: 14),

              // Beat 2 — 2×4 Quick Access Grid (Style A Diagonal Ripple)
              Row(
                children: [
                  Expanded(
                    child: wrapTile(
                      0,
                      0,
                      _QuickTile(
                        icon: Icons.badge_rounded,
                        color: CuPalette.blue(context),
                        label: 'Digital ID',
                        onTap: () => context.push('/profile'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: wrapTile(
                      0,
                      1,
                      _QuickTile(
                        icon: Icons.event_available_rounded,
                        color: CuPalette.orange(context),
                        label: 'Datesheet',
                        onTap: () => context.push('/datesheet'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: wrapTile(
                      0,
                      2,
                      _QuickTile(
                        icon: Icons.notifications_rounded,
                        color: CuPalette.red(context),
                        label: 'Notices',
                        showDot: unreadNotices > 0,
                        onTap: () => context.push('/notices'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: wrapTile(
                      0,
                      3,
                      _QuickTile(
                        icon: Icons.event_note_rounded,
                        color: CuPalette.teal(context),
                        label: 'Leaves',
                        onTap: () => context.push('/leaves'),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: wrapTile(
                      1,
                      0,
                      _QuickTile(
                        icon: Icons.bar_chart_rounded,
                        color: CuPalette.indigoColor(context),
                        label: 'Marks',
                        onTap: () => context.go(
                          '/academics?tab=marks&t=${DateTime.now().microsecondsSinceEpoch}',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: wrapTile(
                      1,
                      1,
                      _QuickTile(
                        icon: Icons.workspace_premium_rounded,
                        color: CuPalette.green(context),
                        label: 'Results',
                        onTap: () => context.go(
                          '/academics?tab=results&t=${DateTime.now().microsecondsSinceEpoch}',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: wrapTile(
                      1,
                      2,
                      _QuickTile(
                        icon: Icons.receipt_long_rounded,
                        color: CuPalette.orange(context),
                        label: 'Fees',
                        onTap: () => context.push('/fees'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: wrapTile(
                      1,
                      3,
                      _QuickTile(
                        icon: Icons.settings_rounded,
                        color: const Color(0xFF8E8E93),
                        label: 'Settings',
                        onTap: () => context.push('/settings'),
                      ),
                    ),
                  ),
                ],
              ),

              // Beat 3 (0.24..0.85 -> 101..322ms) — Subject Risk Watch
              _entranceWrap(
                anim: entranceAnim,
                reduced: reduced,
                startMs: 101,
                endMs: 322,
                offsetY: 14.0,
                child: RepaintBoundary(
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CuSectionHeader(
                      title: 'Subject Risk Watch',
                      padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
                    ),
                    if (shortSubjects.isEmpty)
                      CuGroupedCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 20,
                              color: CuPalette.green(context),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'All subjects on track',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: CuPalette.label(context),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            StatusPill(
                              label: 'All Safe',
                              color: CuPalette.green(context),
                            ),
                          ],
                        ),
                      )
                    else
                      CuInsetGroupedList(
                        dividerIndent: 14,
                        children: [
                          for (final s in shortSubjects.take(4))
                            _RiskWatchRow(
                              subject: s,
                              goalPercent: effectiveGoalPercentForSubject(
                                  prefs, s.subjectCode),
                              isToday: shortTodayCodes.contains(
                                  normalizeSubjectGoalKey(s.subjectCode)),
                              hideValues: hideValues,
                              onTap: () => context.push(
                                '/attendance/${Uri.encodeComponent(s.subjectCode)}',
                              ),
                            ),
                          if (shortSubjects.length > 4)
                            InkWell(
                              onTap: () => context.go('/attendance'),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'View all ${shortSubjects.length} short',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: CuPalette.blue(context),
                                        ),
                                      ),
                                    ),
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
                  ),
                ),
              ),

              // Beat 3 (0.24..0.85 -> 136..357ms, 35ms after Risk Watch) — What Changed
              _entranceWrap(
                anim: entranceAnim,
                reduced: reduced,
                startMs: 136,
                endMs: 357,
                offsetY: 14.0,
                child: RepaintBoundary(
                  child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CuSectionHeader(
                      title: 'What Changed',
                      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                      trailing: sinceLabel != null
                          ? Text(
                              sinceLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: CuPalette.secondaryLabel(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            )
                          : null,
                    ),
                    if (changes.isEmpty)
                      CuGroupedCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        child: Text(
                          "No changes since last sync · You're up to date",
                          style: TextStyle(
                            fontSize: 13,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                      )
                    else
                      CuInsetGroupedList(
                        dividerIndent: 30,
                        children: [
                          for (final item in changes)
                            InkWell(
                              onTap: () => context.push(item.route),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color:
                                            _changeDotColor(context, item.kind),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: CuType.rowTitle.copyWith(
                                              fontSize: 13.8,
                                              color: CuPalette.label(context),
                                            ),
                                          ),
                                          const SizedBox(height: 1.5),
                                          AnimatedSwitcher(
                                            duration: reduced
                                                ? Duration.zero
                                                : const Duration(
                                                    milliseconds: 160),
                                            child: Text(
                                              hideValues &&
                                                      item.maskedSubtitle
                                                          .isNotEmpty
                                                  ? item.maskedSubtitle
                                                  : item.subtitle,
                                              key: ValueKey(
                                                  'diff-$hideValues-${item.title}'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: CuPalette.secondaryLabel(
                                                    context),
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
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
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _estimateHeroHeight(HomeHeroCardData data) {
    var h = 156.0;
    if (data.mode == HomeContextMode.exam) h += 32.0;
    if (data.mealMenuItem != null && data.mealMenuItem!.isNotEmpty) {
      h += data.mealMenuItem!.isSplit ? 46.0 : 36.0;
    }
    if (data.progress != null) h += 16.0;
    if (data.dockedStrip != null) h += 40.0;
    return h;
  }

  void _handleHeroTap(
    BuildContext context,
    HomeHeroCardData card,
    List<SubjectAttendance> attendance,
    AppPreferences prefs,
    AppController ctrl,
  ) {
    switch (card.mode) {
      case HomeContextMode.exam:
        context.push('/datesheet');
      case HomeContextMode.meal:
        showMessPassSheet(context);
      case HomeContextMode.classHours:
      case HomeContextMode.dayBrief:
        if (card.slot != null) {
          _openClassSheet(context, card.slot!, attendance, prefs, ctrl);
        } else {
          context.go('/timetable');
        }
    }
  }

  void _handleDockedTap(
    BuildContext context,
    HomeDockedStrip? strip,
    List<SubjectAttendance> attendance,
    AppPreferences prefs,
    AppController ctrl,
  ) {
    if (strip == null) return;
    switch (strip.action) {
      case HomeDockedAction.qr:
        showMessPassSheet(context);
      case HomeDockedAction.datesheet:
        context.push('/datesheet');
      case HomeDockedAction.timetable:
        context.go('/timetable');
      case HomeDockedAction.classDetail:
        if (strip.slot != null) {
          _openClassSheet(context, strip.slot!, attendance, prefs, ctrl);
        }
      case HomeDockedAction.none:
        break;
    }
  }
}

class _HeroContextCard extends StatelessWidget {
  const _HeroContextCard({
    required this.data,
    required this.hideValues,
    required this.preferredStayMode,
    required this.toneColor,
    required this.rightToneColor,
    required this.dockedToneColor,
    required this.onTapCard,
    required this.onTapDocked,
    required this.onTapQr,
  });

  final HomeHeroCardData data;
  final bool hideValues;
  final String preferredStayMode;
  final Color toneColor;
  final Color rightToneColor;
  final Color dockedToneColor;
  final VoidCallback onTapCard;
  final VoidCallback onTapDocked;
  final VoidCallback onTapQr;

  @override
  Widget build(BuildContext context) {
    final docked = data.dockedStrip;

    return CuGroupedCard(
      padding: EdgeInsets.zero,
      onTap: onTapCard,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3.5, color: toneColor),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (data.kicker == 'LIVE' ||
                                  data.kicker.endsWith(' LIVE'))
                                CuPulsingDot(color: toneColor, size: 6),
                              Text(
                                data.kicker,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: CuType.kicker.copyWith(color: toneColor),
                              ),
                              StatusPill(
                                label: data.badgeLabel,
                                color: toneColor,
                              ),
                            ],
                          ),
                          if (data.showOpenQrButton)
                            GestureDetector(
                              onTap: onTapQr,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4.5,
                                ),
                                decoration: BoxDecoration(
                                  color: CuPalette.blue(context),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Open QR',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            )
                          else if (data.rightBadgeLabel != null)
                            StatusPill(
                              label: hideValues &&
                                      data.rightBadgeLabel!.contains('%')
                                  ? '••%'
                                  : data.rightBadgeLabel!,
                              color: hideValues &&
                                      data.rightBadgeLabel!.contains('%')
                                  ? CuPalette.secondaryLabel(context)
                                  : rightToneColor,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        height: 1.18,
                        color: CuPalette.label(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      data.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: CuPalette.secondaryLabel(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (data.mode == HomeContextMode.exam &&
                        ((data.examStageBadge?.isNotEmpty ?? false) ||
                            (data.examQualifierBadge?.isNotEmpty ?? false) ||
                            (data.roomStatusLabel?.isNotEmpty ?? false))) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          if (data.examStageBadge != null &&
                              data.examStageBadge!.isNotEmpty)
                            StatusPill(
                              label: data.examStageBadge!,
                              color: CuPalette.indigoColor(context),
                            ),
                          if (data.examQualifierBadge != null &&
                              data.examQualifierBadge!.isNotEmpty)
                            StatusPill(
                              label: data.examQualifierBadge!,
                              color: CuPalette.orange(context),
                            ),
                          if (data.roomStatusLabel != null &&
                              data.roomStatusLabel!.isNotEmpty)
                            StatusPill(
                              label: data.roomStatusLabel!,
                              color: data.roomConfirmed
                                  ? CuPalette.green(context)
                                  : CuPalette.secondaryLabel(context),
                            ),
                        ],
                      ),
                    ],
                    if (data.mode == HomeContextMode.meal &&
                        data.mealMenuItem != null &&
                        data.mealMenuItem!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      if (data.mealMenuItem!.isSplit &&
                          (preferredStayMode == 'boys' ||
                              preferredStayMode == 'girls'))
                        Text(
                          preferredStayMode == 'girls'
                              ? data.mealMenuItem!.girls!.trim()
                              : data.mealMenuItem!.boys!.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.28,
                            fontWeight: FontWeight.w500,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        )
                      else
                        MessMenuDishLines(
                          item: data.mealMenuItem!,
                          unifiedMaxLines: 2,
                          fontSize: 12.5,
                          textColor: CuPalette.secondaryLabel(context),
                          preferredStayMode: preferredStayMode,
                        ),
                    ],
                    if (data.progress != null) ...[
                      const SizedBox(height: 9),
                      CuSlimProgressBar(
                        progress: data.progress!,
                        color: toneColor,
                        height: 4.5,
                      ),
                    ],
                    if (docked != null) ...[
                      const SizedBox(height: 10),
                      Divider(
                        height: 0.6,
                        thickness: 0.6,
                        color: CuPalette.separator(context),
                      ),
                      const SizedBox(height: 8),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: docked.action == HomeDockedAction.none
                            ? null
                            : onTapDocked,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                docked.text,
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
                            ),
                            if (docked.attendancePercent != null) ...[
                              const SizedBox(width: 6),
                              StatusPill(
                                label: hideValues
                                    ? '••%'
                                    : '${docked.attendancePercent}%',
                                color: hideValues
                                    ? CuPalette.secondaryLabel(context)
                                    : dockedToneColor,
                              ),
                            ] else if (docked.actionLabel != null) ...[
                              const SizedBox(width: 6),
                              Text(
                                '${docked.actionLabel} ›',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: CuPalette.blue(context),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
    this.showDot = false,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  final bool showDot;

  @override
  Widget build(BuildContext context) => CuPressable(
        enableHaptic: true,
        onTap: onTap,
        child: SizedBox(
          height: 76,
          child: CuGroupedCard(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            radius: 14,
            child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CuAppIconBadge(
                    icon: icon,
                    color: color,
                    size: 34,
                    iconSize: 19,
                  ),
                  if (showDot)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: CuPalette.red(context),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: CuPalette.cardBg(context),
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: CuPalette.label(context),
                ),
              ),
            ],
          ),
        ),
        ),
      );
}

class _RiskWatchRow extends StatelessWidget {
  const _RiskWatchRow({
    required this.subject,
    required this.goalPercent,
    required this.isToday,
    required this.hideValues,
    required this.onTap,
  });

  final SubjectAttendance subject;
  final double goalPercent;
  final bool isToday;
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
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      subject.subjectName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CuType.rowTitle.copyWith(
                        fontSize: 14.2,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                  if (isToday) ...[
                    const SizedBox(width: 6),
                    StatusPill(
                      label: 'Today',
                      color: CuPalette.blue(context),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            AnimatedSwitcher(
              duration: isReducedMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              child: Text(
                hideValues ? '••%' : '${subject.percentage.toStringAsFixed(1)}%',
                key: ValueKey('rw-pct-$hideValues-${subject.subjectCode}'),
                style: TextStyle(
                  fontSize: 13.2,
                  fontWeight: FontWeight.w700,
                  color: hideValues ? CuPalette.secondaryLabel(context) : red,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedSwitcher(
              duration: isReducedMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              child: StatusPill(
                key: ValueKey('rw-pill-$hideValues-${subject.subjectCode}'),
                label: hideValues ? 'Short' : 'Need $need',
                color: red,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
