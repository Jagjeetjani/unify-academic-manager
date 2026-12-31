import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/services/academic_calendar_engine.dart';
import '../../core/services/duo_engine.dart';
import '../../core/services/duo_service.dart';
import '../../core/services/fcm_topic_service.dart';
import '../../core/services/remote_config_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../mess/mess_pass_sheet.dart';
import '../mess/weekly_mess_menu_sheet.dart';
import '../shell/main_shell.dart';
import '../timetable/class_detail_sheet.dart';
import '../timetable/timetable_helpers.dart';
import 'home_context_resolver.dart';
import 'sync_diff_engine.dart';

/// Adaptive, time-aware `Home` tab (strictly zero CGPA/SGPA and zero overall attendance %).
class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key, this.nowOverride});

  /// Optional timestamp override for deterministic widget tests.
  final DateTime? nowOverride;

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  Timer? _tickTimer;
  late final PageController _heroController = PageController();
  int _heroPage = 0;
  String _lastCardOrderSig = '';
  bool _forceUpdateDialogShown = false;

  @override
  void initState() {
    super.initState();
    _tickTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _heroController.dispose();
    super.dispose();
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
    final hideValues = prefs.hideCgpa;
    final use24Hour = prefs.use24HourTime;
    final now = widget.nowOverride ?? DateTime.now();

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
      academicCalendar: state.academicCalendar,
      importantMessages: state.resolvedImportantMessages,
    );
    final orderSig = heroCards.map((c) => c.cardId).join('|');
    if (_lastCardOrderSig.isNotEmpty && _lastCardOrderSig != orderSig) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_heroPage != 0) {
          setState(() => _heroPage = 0);
        }
        if (_heroController.hasClients) {
          final reducedNow = isReducedMotion(context);
          if (reducedNow) {
            _heroController.jumpToPage(0);
          } else {
            _heroController.animateToPage(
              0,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
            );
          }
        }
      });
    }
    _lastCardOrderSig = orderSig;
    final safePage = _heroPage.clamp(0, (heroCards.length - 1).clamp(0, 10));

    final shortTodayCodes = HomeContextResolver.todayShortSubjectCodes(
      now: now,
      timetableEntries: snap.timetable,
      attendanceSubjects: snap.attendance,
      prefs: prefs,
      academicCalendar: state.academicCalendar,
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
    final changes = storedChanges.take(3).toList();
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
    final activeBanner = (state.homeBanner != null &&
            state.homeBanner!.isActive &&
            !state.dismissedBannerIds.contains(state.homeBanner!.id))
        ? state.homeBanner!
        : null;
    final updateInfo = state.appUpdate;
    final showOptionalUpdate =
        updateInfo != null && updateInfo.hasOptionalUpdate();
    if (updateInfo != null &&
        updateInfo.requiresForceUpdate() &&
        !_forceUpdateDialogShown) {
      _forceUpdateDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showForceUpdateDialog(context, updateInfo);
      });
    }

    final homeContent = SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: ctrl.refreshSnapshot,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
          children: [
            // Header: Date + Sync kicker, Home title, and exactly 2 System Blue icons
            Row(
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
                    tooltip: 'Campus Contacts',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      context.push('/contacts');
                    },
                    icon: Icon(
                      Icons.support_agent_rounded,
                      color: CuPalette.blue(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (showOptionalUpdate) ...[
                _HomeUpdateCard(
                  info: updateInfo,
                  onTapUpdate: () => _openHttpsUrl(updateInfo.updateUrl),
                ),
                const SizedBox(height: 10),
              ],
              if (activeBanner != null) ...[
                _HomeAnnouncementBanner(
                  banner: activeBanner,
                  onTap: () {
                    final safeRoute = FcmTopicService.resolveAllowedRoute(
                      {'route': activeBanner.route},
                    );
                    if (safeRoute == null) return;
                    if (safeRoute == '/home' ||
                        safeRoute == '/attendance' ||
                        safeRoute == '/timetable' ||
                        safeRoute.startsWith('/academics')) {
                      context.go(safeRoute);
                    } else {
                      context.push(safeRoute);
                    }
                  },
                  onDismiss: activeBanner.dismissible
                      ? () => ctrl.dismissHomeBanner(activeBanner.id)
                      : null,
                ),
                const SizedBox(height: 10),
              ],

              // ZONE 1 — Adaptive "Now" Hero Card (auto-sized swipeable carousel)
              heroCards.length == 1
                  ? _HeroContextCard(
                      key: ValueKey('hero-card-${heroCards.first.cardId}'),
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
                      dockedLiveDotColor: heroCards.first.dockedStrip != null
                          ? _toneColor(
                              context,
                              heroCards.first.dockedStrip!.liveDotTone,
                            )
                          : CuPalette.red(context),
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
                              : const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Stack(
                            key: const ValueKey('home-hero-carousel'),
                            children: [
                              // Ghost sizer mirrors the active card's exact intrinsic height
                              // at the real viewport width and textScaler with zero dead void.
                              Opacity(
                                opacity: 0.0,
                                child: IgnorePointer(
                                  child: ExcludeSemantics(
                                    child: _HeroContextCard(
                                      data: heroCards[safePage],
                                      hideValues: hideValues,
                                      preferredStayMode: prefs.stayMode,
                                      toneColor: _toneColor(
                                          context, heroCards[safePage].accentTone),
                                      rightToneColor: _toneColor(context,
                                          heroCards[safePage].rightBadgeTone),
                                      dockedToneColor:
                                          heroCards[safePage].dockedStrip != null
                                              ? _toneColor(
                                                  context,
                                                  heroCards[safePage]
                                                      .dockedStrip!
                                                      .attendanceTone,
                                                )
                                              : CuPalette.secondaryLabel(context),
                                      dockedLiveDotColor:
                                          heroCards[safePage].dockedStrip != null
                                              ? _toneColor(
                                                  context,
                                                  heroCards[safePage]
                                                      .dockedStrip!
                                                      .liveDotTone,
                                                )
                                              : CuPalette.red(context),
                                      disablePulse: true,
                                      onTapCard: () {},
                                      onTapDocked: () {},
                                      onTapQr: () {},
                                    ),
                                  ),
                                ),
                              ),
                              Positioned.fill(
                                child: PageView.builder(
                                  controller: _heroController,
                                  itemCount: heroCards.length,
                                  onPageChanged: (i) =>
                                      setState(() => _heroPage = i),
                                  itemBuilder: (_, i) {
                                    final card = heroCards[i];
                                    return SingleChildScrollView(
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      child: Padding(
                                        padding: const EdgeInsets.only(right: 2),
                                        child: _HeroContextCard(
                                          key: ValueKey('hero-card-${card.cardId}'),
                                          data: card,
                                          hideValues: hideValues,
                                          preferredStayMode: prefs.stayMode,
                                          toneColor: _toneColor(
                                              context, card.accentTone),
                                          rightToneColor: _toneColor(
                                              context, card.rightBadgeTone),
                                          dockedToneColor: card.dockedStrip != null
                                              ? _toneColor(
                                                  context,
                                                  card.dockedStrip!
                                                      .attendanceTone,
                                                )
                                              : CuPalette.secondaryLabel(context),
                                          dockedLiveDotColor:
                                              card.dockedStrip != null
                                                  ? _toneColor(
                                                      context,
                                                      card.dockedStrip!
                                                          .liveDotTone,
                                                    )
                                                  : CuPalette.red(context),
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
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < heroCards.length; i++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 3),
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
              const SizedBox(height: 14),

              if (state.duoState.isPaired) ...[
                _HomeDuoLiveCard(
                  now: now,
                  duoState: state.duoState,
                  myTimetable: snap.timetable,
                  academicCalendar: state.academicCalendar,
                  use24Hour: use24Hour,
                  onTap: () => context.push('/duo'),
                ),
                const SizedBox(height: 14),
              ],

              // ZONE 2 — Balanced 2×4 Quick Access Grid (unified Home plane)
              Row(
                children: [
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.badge_rounded,
                      color: CuPalette.blue(context),
                      label: 'Digital ID',
                      onTap: () => context.push('/profile'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.event_available_rounded,
                      color: CuPalette.orange(context),
                      label: 'Datesheet',
                      onTap: () => context.push('/datesheet'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.notifications_rounded,
                      color: CuPalette.red(context),
                      label: 'Notices',
                      showDot: unreadNotices > 0,
                      onTap: () => context.push('/notices'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.flight_takeoff_rounded,
                      color: CuPalette.teal(context),
                      label: 'Leaves',
                      onTap: () => context.push('/leaves'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.bar_chart_rounded,
                      color: CuPalette.indigoColor(context),
                      label: 'Marks',
                      onTap: () => context.go(
                        '/academics?tab=marks&t=${DateTime.now().microsecondsSinceEpoch}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.workspace_premium_rounded,
                      color: CuPalette.green(context),
                      label: 'Results',
                      onTap: () => context.go(
                        '/academics?tab=results&t=${DateTime.now().microsecondsSinceEpoch}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.receipt_long_rounded,
                      color: CuPalette.orange(context),
                      label: 'Fees',
                      onTap: () => context.push('/fees'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickTile(
                      icon: Icons.settings_rounded,
                      color: const Color(0xFF8E8E93),
                      label: 'Settings',
                      onTap: () => context.push('/settings'),
                    ),
                  ),
                ],
              ),

              // ZONE 3 — Subject Risk Watch
              Column(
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

              // ZONE 4 — What Changed
              Column(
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
          ],
        ),
      ),
    );

    return Scaffold(
      body: homeContent,
    );
  }

  Future<void> _openHttpsUrl(String raw) async {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https') return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _showForceUpdateDialog(BuildContext context, AppUpdateConfig info) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Update Required'),
          content: Text(
            info.notes.isNotEmpty
                ? info.notes
                : 'Please update Unify to version ${info.latestVersion} to continue.',
          ),
          actions: [
            if (info.updateUrl.trim().startsWith('https://'))
              FilledButton(
                onPressed: () => _openHttpsUrl(info.updateUrl),
                child: const Text('Update Now'),
              ),
          ],
        ),
      ),
    );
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
        if (card.cardId == 'holiday') {
          context.push('/calendar');
        } else if (card.slot != null) {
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
      case HomeDockedAction.calendar:
        context.push('/calendar');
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
    super.key,
    required this.data,
    required this.hideValues,
    required this.preferredStayMode,
    required this.toneColor,
    required this.rightToneColor,
    required this.dockedToneColor,
    required this.dockedLiveDotColor,
    this.disablePulse = false,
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
  final Color dockedLiveDotColor;
  final bool disablePulse;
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
                                disablePulse
                                    ? Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: toneColor,
                                          shape: BoxShape.circle,
                                        ),
                                      )
                                    : CuPulsingDot(color: toneColor, size: 6),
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
                    if (data.contextPill != null &&
                        data.contextPill!.isNotEmpty) ...[
                      const SizedBox(height: 7),
                      StatusPill(
                        label: data.contextPill!,
                        color: CuPalette.blue(context),
                      ),
                    ],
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
                            if (docked.showLiveDot) ...[
                              disablePulse
                                  ? Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: dockedLiveDotColor,
                                        shape: BoxShape.circle,
                                      ),
                                    )
                                  : CuPulsingDot(
                                      color: dockedLiveDotColor,
                                      size: 6,
                                    ),
                              const SizedBox(width: 6),
                            ],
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

class _HomeDuoLiveCard extends StatelessWidget {
  const _HomeDuoLiveCard({
    required this.now,
    required this.duoState,
    required this.myTimetable,
    required this.academicCalendar,
    required this.use24Hour,
    required this.onTap,
  });

  final DateTime now;
  final DuoLinkState duoState;
  final List<TimetableSlot> myTimetable;
  final AcademicCalendar? academicCalendar;
  final bool use24Hour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final partner = duoState.partnerProfile!;
    final mySlots = duoState.myProfile?.slots ??
        DuoMemberProfile.slotsFromTimetable(
          myTimetable,
          shareRooms: duoState.myProfile?.shareRooms ?? false,
        );
    final status = DuoEngine.resolvePartnerStatus(
      now,
      partner,
      academicCalendar: academicCalendar,
      use24Hour: use24Hour,
    );
    final breaks = DuoEngine.computeCommonBreaks(
      now,
      mySlots,
      partner.slots,
      academicCalendar: academicCalendar,
    );
    final primary = Theme.of(context).colorScheme.primary;
    final green = CuPalette.green(context);
    final isDark = CuPalette.isDark(context);
    final accent = status.isFree ? green : primary;
    final breakPill = breaks.isHoliday
        ? 'Holiday'
        : (breaks.nextMeetup == null
            ? 'No break'
            : (breaks.nextMeetup!.isActiveNow
                ? 'Now · ${DuoEngine.formatDuration(breaks.nextMeetup!.minutesRemaining)}'
                : DuoEngine.formatMinutes(
                    breaks.nextMeetup!.startMin,
                    use24Hour: use24Hour,
                  )));
    final cardSurface = Theme.of(context).cardTheme.color ??
        (isDark ? CuPalette.darkCard : CuPalette.lightCard);
    final hasBreak = breaks.isHoliday || breaks.nextMeetup != null;

    return CuGroupedCard(
      key: const ValueKey('home-duo-live-card'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      borderColor: accent.withValues(alpha: isDark ? 0.34 : 0.22),
      onTap: onTap,
      child: Row(
        children: [
          // Connected dual mini-orbs matching /duo hero aesthetic
          SizedBox(
            width: 44,
            height: 28,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: primary.withValues(alpha: isDark ? 0.22 : 0.14),
                    border: Border.all(
                      color: primary.withValues(alpha: 0.55),
                      width: 1.2,
                    ),
                  ),
                  child: Icon(Icons.person_rounded, size: 14, color: primary),
                ),
                Positioned(
                  left: 16,
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cardSurface,
                      border: Border.all(color: cardSurface, width: 1.6),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent.withValues(alpha: isDark ? 0.24 : 0.14),
                        border: Border.all(color: accent, width: 1.3),
                      ),
                      child: Center(
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  partner.nickname,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(context),
                  ),
                ),
                const SizedBox(height: 1.5),
                Text(
                  status.headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: status.isFree ? FontWeight.w600 : FontWeight.w500,
                    color: status.isFree
                        ? green
                        : CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusPill(
            label: breakPill,
            color: hasBreak ? green : CuPalette.secondaryLabel(context),
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: CuPalette.tertiaryLabel(context),
          ),
        ],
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
  Widget build(BuildContext context) {
    final textScale =
        MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5);
    final tileHeight = 76.0 + (textScale - 1.0) * 26.0;
    return CuPressable(
      enableHaptic: true,
      onTap: onTap,
      child: SizedBox(
        height: tileHeight,
        child: CuGroupedCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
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
              child: Wrap(
                spacing: 6,
                runSpacing: 3,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    subject.subjectName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CuType.rowTitle.copyWith(
                      fontSize: 14.2,
                      color: CuPalette.label(context),
                    ),
                  ),
                  if (isToday)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: StatusPill(
                        label: 'Today',
                        color: CuPalette.blue(context),
                      ),
                    ),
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

class _HomeAnnouncementBanner extends StatelessWidget {
  const _HomeAnnouncementBanner({
    required this.banner,
    required this.onTap,
    this.onDismiss,
  });

  final HomeBannerConfig banner;
  final VoidCallback onTap;
  final VoidCallback? onDismiss;

  Color _toneColor(BuildContext context) => switch (banner.tone) {
        'warning' => CuPalette.orange(context),
        'urgent' => CuPalette.red(context),
        'success' => CuPalette.green(context),
        _ => CuPalette.blue(context),
      };

  @override
  Widget build(BuildContext context) {
    final tone = _toneColor(context);
    return CuGroupedCard(
      padding: EdgeInsets.zero,
      onTap: banner.route.isNotEmpty ? onTap : null,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 3.5, color: tone),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                child: Row(
                  children: [
                    Icon(Icons.campaign_rounded, size: 18, color: tone),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (banner.title.isNotEmpty)
                            Text(
                              banner.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: CuPalette.label(context),
                              ),
                            ),
                          if (banner.body.isNotEmpty)
                            Text(
                              banner.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: CuPalette.secondaryLabel(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (onDismiss != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Dismiss banner',
                        onPressed: onDismiss,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      )
                    else
                      const SizedBox(width: 6),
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

class _HomeUpdateCard extends StatelessWidget {
  const _HomeUpdateCard({
    required this.info,
    required this.onTapUpdate,
  });

  final AppUpdateConfig info;
  final VoidCallback onTapUpdate;

  @override
  Widget build(BuildContext context) {
    final blue = CuPalette.blue(context);
    return CuGroupedCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: blue.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.system_update_rounded, size: 19, color: blue),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Update Available',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(context),
                  ),
                ),
                Text(
                  info.notes.isNotEmpty
                      ? info.notes
                      : 'Version ${info.latestVersion} is ready',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ],
            ),
          ),
          if (info.updateUrl.trim().startsWith('https://')) ...[
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: blue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              onPressed: onTapUpdate,
              child: const Text(
                'Update',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
