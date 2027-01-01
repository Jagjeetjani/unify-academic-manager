import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/services/duo_engine.dart';
import '../../core/services/duo_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../shell/main_shell.dart';

/// Dedicated OLED Dark / Light Duo Mode v1 screen (`/duo`) for anonymous
/// 1-to-1 schedule sync. Zero curfew/bus cutoff or stay-mode clutter.
class DuoPage extends ConsumerStatefulWidget {
  const DuoPage({super.key, this.nowOverride});

  /// Optional timestamp override for deterministic widget tests.
  final DateTime? nowOverride;

  @override
  ConsumerState<DuoPage> createState() => _DuoPageState();
}

class _DuoPageState extends ConsumerState<DuoPage> {
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  late final TextEditingController _nickCtrl;
  late final TextEditingController _codeCtrl;
  late final FocusNode _codeFocus;
  bool _shareRooms = false;
  bool _initializedForm = false;
  int _pairTab = 0; // 0 = Generate Code, 1 = Enter Partner's Code

  late int _bunkWeekday;
  bool _includeLabs = false;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _nickCtrl = TextEditingController();
    _codeCtrl = TextEditingController();
    _codeFocus = FocusNode();
    _codeCtrl.addListener(_onCodeChanged);
    _codeFocus.addListener(_onCodeChanged);
    final wd = (widget.nowOverride ?? DateTime.now()).weekday;
    _bunkWeekday = wd >= 1 && wd <= 6 ? wd : 1;
    _tickTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  void _onCodeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _codeCtrl.removeListener(_onCodeChanged);
    _codeFocus.removeListener(_onCodeChanged);
    _codeFocus.dispose();
    _nickCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _ensureFormSeeded(AppState state, AppController ctrl) {
    if (_initializedForm) return;
    _initializedForm = true;
    final my = state.duoState.myProfile;
    _nickCtrl.text = my?.nickname ?? ctrl.defaultDuoNickname;
    _shareRooms = my?.shareRooms ?? false;
  }

  String _initialFor(String name, {String fallback = 'Y'}) {
    final clean = name.trim();
    if (clean.isEmpty) return fallback;
    return clean.substring(0, 1).toUpperCase();
  }

  void _openSettingsSheet(
    BuildContext context,
    AppState state,
    AppController ctrl,
  ) {
    final my = state.duoState.myProfile;
    final nickController = TextEditingController(
      text: my?.nickname ?? ctrl.defaultDuoNickname,
    );
    var share = my?.shareRooms ?? false;

    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final theme = Theme.of(ctx);
          final bg = theme.cardTheme.color ??
              (CuPalette.isDark(ctx) ? CuPalette.darkCard : CuPalette.lightCard);
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                border: Border(
                  top: BorderSide(color: theme.dividerColor, width: 0.6),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: CuPalette.tertiaryLabel(ctx),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Duo Settings',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: CuPalette.label(ctx),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nickController,
                      maxLength: 32,
                      decoration: const InputDecoration(
                        labelText: 'Nickname',
                        counterText: '',
                        suffixIcon: Icon(Icons.edit_outlined, size: 18),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 2),
                      title: Text(
                        'Share Classroom Codes',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: CuPalette.label(ctx),
                        ),
                      ),
                      subtitle: Text(
                        share
                            ? 'Shows exact room (e.g. C3-204) when busy'
                            : 'Hidden — shows only "In class"',
                        style: TextStyle(
                          fontSize: 12,
                          color: CuPalette.secondaryLabel(ctx),
                        ),
                      ),
                      value: share,
                      onChanged: (v) => setSheetState(() => share = v),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () async {
                        await ctrl.updateDuoProfile(
                          nickname: nickController.text,
                          shareRooms: share,
                        );
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                      },
                      child: const Text('Save Changes'),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: ctx,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('Unlink Duo?'),
                            content: const Text(
                              'This removes the shared schedule link for both you and your partner.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dCtx, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: CuPalette.red(dCtx),
                                ),
                                onPressed: () => Navigator.pop(dCtx, true),
                                child: const Text('Unlink'),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          final ok = await ctrl.unlinkDuo();
                          if (ok && sheetCtx.mounted) {
                            Navigator.of(sheetCtx).pop();
                          }
                        }
                      },
                      child: Text(
                        'Unlink Duo',
                        style: TextStyle(
                          color: CuPalette.red(ctx),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(nickController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    _ensureFormSeeded(state, ctrl);
    final duo = state.duoState;
    final now = widget.nowOverride ?? DateTime.now();
    final use24 = state.preferences.use24HourTime;
    final bottomPad =
        kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Duo Mode'),
        actions: [
          if (duo.isPaired) ...[
            IconButton(
              tooltip: 'Refresh Duo',
              onPressed: state.duoBusy ? null : () => ctrl.syncDuo(force: true),
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: 'Duo Settings',
              onPressed: () => _openSettingsSheet(context, state, ctrl),
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPad),
        children: [
          if (state.duoError != null && state.duoError!.isNotEmpty) ...[
            CuGroupedCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              borderColor: CuPalette.red(context).withValues(alpha: 0.4),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: CuPalette.red(context),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      state.duoError!,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: CuPalette.red(context),
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: ctrl.clearDuoError,
                    child: Icon(
                      Icons.close_rounded,
                      size: 17,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (!duo.isPaired)
            _buildUnpairedView(context, state, ctrl, duo)
          else
            _buildPairedView(context, state, duo, now, use24),
        ],
      ),
    );
  }

  Widget _buildUnpairedView(
    BuildContext context,
    AppState state,
    AppController ctrl,
    DuoLinkState duo,
  ) {
    final activeCode = duo.validActiveCode;
    final primary = Theme.of(context).colorScheme.primary;
    final green = CuPalette.green(context);
    final isDark = CuPalette.isDark(context);
    final myInitial = _initialFor(
      _nickCtrl.text.isNotEmpty ? _nickCtrl.text : ctrl.defaultDuoNickname,
    );
    final reduced = isReducedMotion(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact Connected-Orb Visual Hero
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 18),
          child: Column(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: isDark ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'PRIVATE 1-TO-1 SCHEDULE SYNC',
                  style: CuType.kicker.copyWith(
                    fontSize: 10.5,
                    letterSpacing: 0.7,
                    color: primary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Link timetables for live free status, common breaks, and joint bunks.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.32,
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 22),
              _UnpairedOrbConnector(
                myInitial: myInitial,
                activeLabel:
                    activeCode != null ? 'Waiting for partner' : 'Ready to pair',
                activeColor: activeCode != null ? green : primary,
              ),
            ],
          ),
        ),

        // Card 1 — Your Profile (Compact & Clean)
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'YOUR PROFILE',
                style: CuType.kicker.copyWith(
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nickCtrl,
                maxLength: 32,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Your Nickname',
                  counterText: '',
                  suffixIcon: Icon(Icons.edit_outlined, size: 18),
                ),
              ),
              const SizedBox(height: 8),
              Divider(
                height: 0.6,
                thickness: 0.6,
                color: Theme.of(context).dividerColor,
              ),
              const SizedBox(height: 4),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Share Classroom Codes',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: CuPalette.label(context),
                  ),
                ),
                subtitle: Text(
                  _shareRooms
                      ? 'Shows exact room (e.g. C3-204) when busy'
                      : 'Hidden — shows only "In class"',
                  style: TextStyle(
                    fontSize: 12,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
                value: _shareRooms,
                onChanged: (v) => setState(() => _shareRooms = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Card 2 — Connect with Partner (Unified Segmented Switcher)
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'CONNECT WITH PARTNER',
                style: CuType.kicker.copyWith(
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 12),
              _SegmentedPairSwitcher(
                selectedIndex: _pairTab,
                onSelect: (idx) {
                  if (_pairTab == idx) return;
                  HapticFeedback.selectionClick();
                  setState(() => _pairTab = idx);
                },
              ),
              const SizedBox(height: 16),
              reduced
                  ? (_pairTab == 0
                      ? _buildGenerateCodeTab(context, state, ctrl, activeCode)
                      : _buildEnterCodeTab(context, state, ctrl))
                  : AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _pairTab == 0
                          ? _buildGenerateCodeTab(context, state, ctrl, activeCode)
                          : _buildEnterCodeTab(context, state, ctrl),
                    ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Valid for 10 minutes · Zero UID or marks leave your device.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            color: CuPalette.tertiaryLabel(context),
          ),
        ),
      ],
    );
  }

  Widget _buildGenerateCodeTab(
    BuildContext context,
    AppState state,
    AppController ctrl,
    DuoPairingCode? activeCode,
  ) {
    final green = CuPalette.green(context);
    final digits = activeCode?.code.split('') ?? const <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (activeCode != null) ...[
          _OtpDigitRow(
            digits: digits,
            accent: green,
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              _CodeExpiryCountdown(expiresAt: activeCode.expiresAt),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: activeCode.code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Code copied')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text(
                  'Copy',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        FilledButton.icon(
          onPressed: state.duoBusy
              ? null
              : () => ctrl.generateDuoCode(
                    nickname: _nickCtrl.text,
                    shareRooms: _shareRooms,
                  ),
          icon: const Icon(Icons.key_rounded, size: 18),
          label: Text(
            activeCode == null ? 'Generate 6-Digit Code' : 'Generate New Code',
          ),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildEnterCodeTab(
    BuildContext context,
    AppState state,
    AppController ctrl,
  ) {
    final canPair = _codeCtrl.text.trim().length == 6 && !state.duoBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OtpCodeInput(
          controller: _codeCtrl,
          focusNode: _codeFocus,
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: canPair
              ? () => ctrl.redeemDuoCode(
                    code: _codeCtrl.text,
                    nickname: _nickCtrl.text,
                    shareRooms: _shareRooms,
                  )
              : null,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 13),
          ),
          child: const Text('Pair Duo'),
        ),
      ],
    );
  }

  Widget _buildPairedView(
    BuildContext context,
    AppState state,
    DuoLinkState duo,
    DateTime now,
    bool use24,
  ) {
    final partner = duo.partnerProfile!;
    final mySlots = duo.myProfile?.slots ??
        DuoMemberProfile.slotsFromTimetable(
          state.snapshot?.timetable ?? const [],
          shareRooms: duo.myProfile?.shareRooms ?? false,
        );
    final myNickname = duo.myProfile?.nickname ??
        ref.read(appControllerProvider.notifier).defaultDuoNickname;
    final myProfile = duo.myProfile ??
        DuoMemberProfile.build(
          userKey: duo.userKey,
          nickname: myNickname,
          stayMode: 'H',
          shareRooms: false,
          rawSlots: mySlots,
        );

    final myStatus = DuoEngine.resolvePartnerStatus(
      now,
      myProfile,
      academicCalendar: state.academicCalendar,
      use24Hour: use24,
    );
    final partnerStatus = DuoEngine.resolvePartnerStatus(
      now,
      partner,
      academicCalendar: state.academicCalendar,
      use24Hour: use24,
    );
    final breaks = DuoEngine.computeCommonBreaks(
      now,
      mySlots,
      partner.slots,
      academicCalendar: state.academicCalendar,
    );
    final bestBunk = DuoEngine.findBestBunkTogether(
      targetWeekday: _bunkWeekday,
      mySlots: mySlots,
      partnerSlots: partner.slots,
      myAttendance: state.snapshot?.attendance ?? const [],
      includeLabs: _includeLabs,
      targetPercent: state.preferences.targetAttendance,
    );

    final primary = Theme.of(context).colorScheme.primary;
    final green = CuPalette.green(context);
    final myAccent = myStatus.isFree ? green : primary;
    final partnerAccent = partnerStatus.isFree ? green : primary;
    final syncedLabel = duo.lastSyncedAt != null
        ? 'Synced ${DateFormat(use24 ? 'HH:mm' : 'h:mm a').format(duo.lastSyncedAt!)}'
        : 'Cached locally';

    final meetupPillText = breaks.isHoliday
        ? 'Campus Holiday'
        : (breaks.nextMeetup == null
            ? 'No break left'
            : (breaks.nextMeetup!.isActiveNow
                ? 'Free Now · ${DuoEngine.formatDuration(breaks.nextMeetup!.minutesRemaining)}'
                : 'Next Meetup · ${DuoEngine.formatMinutes(breaks.nextMeetup!.startMin, use24Hour: use24)} · ${DuoEngine.formatDuration(breaks.nextMeetup!.durationMinutes)}'));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Connected Dual-Ring Status Hero
        CuGroupedCard(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
          borderColor: (breaks.nextMeetup?.isActiveNow == true || breaks.isHoliday)
              ? green.withValues(alpha: CuPalette.isDark(context) ? 0.36 : 0.24)
              : null,
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _StatusAvatarColumn(
                      initial: _initialFor(myNickname, fallback: 'Y'),
                      name: 'You',
                      statusText: myStatus.headline,
                      accent: myAccent,
                      isFree: myStatus.isFree,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: _PairedBridgeIcon(
                      accent: breaks.nextMeetup?.isActiveNow == true ||
                              breaks.isHoliday
                          ? green
                          : primary,
                    ),
                  ),
                  Expanded(
                    child: _StatusAvatarColumn(
                      initial: _initialFor(partner.nickname, fallback: 'P'),
                      name: partner.nickname,
                      statusText: partnerStatus.headline,
                      accent: partnerAccent,
                      isFree: partnerStatus.isFree,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6.5),
                decoration: BoxDecoration(
                  color: (breaks.nextMeetup != null || breaks.isHoliday
                          ? green
                          : CuPalette.secondaryLabel(context))
                      .withValues(
                    alpha: CuPalette.isDark(context) ? 0.16 : 0.10,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  meetupPillText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: breaks.nextMeetup != null || breaks.isHoliday
                        ? green
                        : CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (partnerStatus.workingSaturdayNote != null) ...[
                const SizedBox(height: 8),
                StatusPill(
                  label: partnerStatus.workingSaturdayNote!,
                  color: primary,
                ),
              ],
              const SizedBox(height: 10),
              Text(
                syncedLabel,
                style: TextStyle(
                  fontSize: 11,
                  color: CuPalette.tertiaryLabel(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Common Breaks Today Card (Timeline-style list)
        CuGroupedCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'COMMON BREAKS TODAY',
                style: CuType.kicker.copyWith(
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 10),
              if (breaks.isHoliday)
                Row(
                  children: [
                    Icon(Icons.celebration_rounded, size: 18, color: green),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Campus Holiday · ${breaks.holidayTitle ?? 'Free all day'}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: green,
                        ),
                      ),
                    ),
                  ],
                )
              else if (breaks.windows.isEmpty)
                Text(
                  'No overlapping 20m+ free windows remain today.',
                  style: TextStyle(
                    fontSize: 13,
                    color: CuPalette.secondaryLabel(context),
                  ),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < breaks.windows.length; i++)
                      _BreakTimelineRow(
                        window: breaks.windows[i],
                        isNext: identical(breaks.windows[i], breaks.nextMeetup),
                        isLast: i == breaks.windows.length - 1,
                        use24Hour: use24,
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Bunk Together Card
        CuGroupedCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'BUNK TOGETHER FINDER',
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Include Labs',
                        style: TextStyle(
                          fontSize: 12,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Switch.adaptive(
                        value: _includeLabs,
                        onChanged: (v) => setState(() => _includeLabs = v),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < _weekdays.length; i++) ...[
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _bunkWeekday = i + 1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          decoration: BoxDecoration(
                            color: _bunkWeekday == i + 1
                                ? primary
                                : CuPalette.secondaryFill(context),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _weekdays[i],
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _bunkWeekday == i + 1
                                  ? Theme.of(context).colorScheme.onPrimary
                                  : CuPalette.label(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (i < _weekdays.length - 1) const SizedBox(width: 5),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              if (bestBunk == null)
                Text(
                  'No 1-lecture skip aligns with a free window on ${_weekdays[_bunkWeekday - 1]}.',
                  style: TextStyle(
                    fontSize: 13,
                    color: CuPalette.secondaryLabel(context),
                  ),
                )
              else ...[
                Text(
                  'Skip ${bestBunk.slot.label}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Unlocks ${DuoEngine.formatMinutes(bestBunk.windowStartMin, use24Hour: use24)} – ${DuoEngine.formatMinutes(bestBunk.windowEndMin, use24Hour: use24)} (${DuoEngine.formatDuration(bestBunk.resultingGapMinutes)})',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StatusPill(
                      label:
                          '+${DuoEngine.formatDuration(bestBunk.extraMinutesGained)} gap',
                      color: primary,
                    ),
                    StatusPill(
                      label: bestBunk.hasAttendanceData
                          ? (bestBunk.isAttendanceSafe
                              ? '${bestBunk.projectedPercent!.toStringAsFixed(1)}% · Safe ≥ ${bestBunk.goalPercent.round()}%'
                              : '${bestBunk.projectedPercent!.toStringAsFixed(1)}% · Below ${bestBunk.goalPercent.round()}%')
                          : 'No attendance record',
                      color: !bestBunk.hasAttendanceData
                          ? CuPalette.secondaryLabel(context)
                          : (bestBunk.isAttendanceSafe
                              ? green
                              : CuPalette.orange(context)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _UnpairedOrbConnector extends StatelessWidget {
  const _UnpairedOrbConnector({
    required this.myInitial,
    required this.activeLabel,
    required this.activeColor,
  });

  final String myInitial;
  final String activeLabel;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final primary = Theme.of(context).colorScheme.primary;
    final cardSurface = Theme.of(context).cardTheme.color ??
        (isDark ? CuPalette.darkCard : CuPalette.lightCard);
    final dashedColor = CuPalette.tertiaryLabel(context);

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Left filled ring — You
            Column(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: primary.withValues(alpha: isDark ? 0.22 : 0.12),
                    border: Border.all(
                      color: primary.withValues(alpha: isDark ? 0.65 : 0.45),
                      width: 1.6,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    myInitial,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'You',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: CuPalette.label(context),
                  ),
                ),
              ],
            ),

            // Connector wave + glowing centered link icon
            SizedBox(
              width: 108,
              height: 64,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: 1.5,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          primary.withValues(alpha: 0.45),
                          activeColor.withValues(alpha: 0.85),
                          dashedColor.withValues(alpha: 0.35),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: activeColor.withValues(alpha: isDark ? 0.18 : 0.12),
                    ),
                  ),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cardSurface,
                      border: Border.all(
                        color: activeColor.withValues(alpha: 0.65),
                        width: 1.3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: activeColor.withValues(alpha: isDark ? 0.32 : 0.20),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.link_rounded,
                      size: 18,
                      color: activeColor,
                    ),
                  ),
                ],
              ),
            ),

            // Right dashed ring — Partner ?
            Column(
              children: [
                CustomPaint(
                  painter: _DashedCirclePainter(color: dashedColor),
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: Center(
                      child: Text(
                        '?',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: CuPalette.tertiaryLabel(context),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Partner',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          activeLabel,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: activeColor,
          ),
        ),
      ],
    );
  }
}

class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 1;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const dashCount = 16;
    const step = (2 * math.pi) / dashCount;
    const sweep = step * 0.52;
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * step, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _SegmentedPairSwitcher extends StatelessWidget {
  const _SegmentedPairSwitcher({
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  static const _labels = ['Generate Code', "Enter Partner's Code"];

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final reduced = isReducedMotion(context);
    final thumbColor = isDark ? CuPalette.darkActiveThumb : CuPalette.lightCard;

    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: CuPalette.secondaryFill(context),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment:
                selectedIndex == 0 ? Alignment.centerLeft : Alignment.centerRight,
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              child: Container(
                height: double.infinity,
                decoration: BoxDecoration(
                  color: thumbColor,
                  borderRadius: BorderRadius.circular(9.5),
                  boxShadow: isDark
                      ? null
                      : const [
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < _labels.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(i),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            _labels[i],
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: selectedIndex == i
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selectedIndex == i
                                  ? CuPalette.label(context)
                                  : CuPalette.secondaryLabel(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OtpDigitRow extends StatelessWidget {
  const _OtpDigitRow({
    required this.digits,
    required this.accent,
    this.activeIndex,
  });

  final List<String> digits;
  final Color accent;
  final int? activeIndex;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final boxFill = CuPalette.secondaryFill(context)
        .withValues(alpha: isDark ? 0.65 : 0.52);

    return Row(
      children: [
        for (var i = 0; i < 6; i++) ...[
          Expanded(
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                color: boxFill,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: activeIndex == i
                      ? accent
                      : (i < digits.length
                          ? accent.withValues(alpha: isDark ? 0.5 : 0.35)
                          : Theme.of(context).dividerColor),
                  width: activeIndex == i ? 1.6 : 0.8,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                i < digits.length ? digits[i] : '',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: CuPalette.label(context),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (i < 5) const SizedBox(width: 7),
        ],
      ],
    );
  }
}

class _OtpCodeInput extends StatelessWidget {
  const _OtpCodeInput({
    required this.controller,
    required this.focusNode,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final text = controller.text;
    final digits = text.split('');
    final activeIdx =
        focusNode.hasFocus ? (digits.length < 6 ? digits.length : 5) : null;

    return GestureDetector(
      onTap: () => focusNode.requestFocus(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          _OtpDigitRow(
            digits: digits,
            accent: primary,
            activeIndex: activeIdx,
          ),
          Positioned.fill(
            child: Opacity(
              opacity: 0.0,
              child: TextField(
                key: const ValueKey('duo-otp-input'),
                controller: controller,
                focusNode: focusNode,
                keyboardType: TextInputType.number,
                maxLength: 6,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  counterText: '',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusAvatarColumn extends StatelessWidget {
  const _StatusAvatarColumn({
    required this.initial,
    required this.name,
    required this.statusText,
    required this.accent,
    required this.isFree,
  });

  final String initial;
  final String name;
  final String statusText;
  final Color accent;
  final bool isFree;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: isDark ? 0.20 : 0.12),
                border: Border.all(
                  color: accent.withValues(alpha: isDark ? 0.65 : 0.45),
                  width: 1.8,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).cardTheme.color ??
                        (isDark ? CuPalette.darkCard : CuPalette.lightCard),
                    width: 2,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: CuPalette.label(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          statusText,
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isFree ? FontWeight.w600 : FontWeight.w500,
            color: isFree ? accent : CuPalette.secondaryLabel(context),
            height: 1.25,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _PairedBridgeIcon extends StatelessWidget {
  const _PairedBridgeIcon({required this.accent});
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    return Container(
      width: 30,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accent.withValues(alpha: isDark ? 0.18 : 0.12),
      ),
      child: Icon(Icons.link_rounded, size: 17, color: accent),
    );
  }
}

class _BreakTimelineRow extends StatelessWidget {
  const _BreakTimelineRow({
    required this.window,
    required this.isNext,
    required this.isLast,
    required this.use24Hour,
  });

  final CommonBreakWindow window;
  final bool isNext;
  final bool isLast;
  final bool use24Hour;

  @override
  Widget build(BuildContext context) {
    final green = CuPalette.green(context);
    final dotColor = window.isActiveNow || isNext
        ? green
        : CuPalette.tertiaryLabel(context);
    final range =
        '${DuoEngine.formatMinutes(window.startMin, use24Hour: use24Hour)} – ${DuoEngine.formatMinutes(window.endMin, use24Hour: use24Hour)}';
    final statusTag = window.isActiveNow
        ? 'Now'
        : (isNext ? 'Up next' : null);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 6),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.4,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: Theme.of(context).dividerColor,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          range,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: window.isActiveNow || isNext
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (statusTag != null)
                          Text(
                            statusTag,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: green,
                            ),
                          ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: DuoEngine.formatDuration(window.durationMinutes),
                    color: window.isActiveNow || isNext
                        ? green
                        : CuPalette.secondaryLabel(context),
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

class _CodeExpiryCountdown extends StatefulWidget {
  const _CodeExpiryCountdown({required this.expiresAt});
  final DateTime expiresAt;

  @override
  State<_CodeExpiryCountdown> createState() => _CodeExpiryCountdownState();
}

class _CodeExpiryCountdownState extends State<_CodeExpiryCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diff = widget.expiresAt.difference(DateTime.now());
    final expired = diff.isNegative || diff.inSeconds <= 0;
    final color = expired ? CuPalette.red(context) : CuPalette.green(context);
    final isDark = CuPalette.isDark(context);
    final label = expired
        ? 'Expired'
        : 'Expires in ${diff.inMinutes}:${(diff.inSeconds % 60).toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
