import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/services/duo_engine.dart';
import '../../core/services/duo_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';

/// Dedicated OLED Duo Mode v1 screen (`/duo`) for anonymous 1-to-1 schedule sync.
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
  String _stayMode = 'H';
  int? _cutoffMin;
  bool _shareRooms = false;
  bool _initializedForm = false;

  late int _bunkWeekday;
  bool _includeLabs = false;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _nickCtrl = TextEditingController();
    _codeCtrl = TextEditingController();
    final wd = (widget.nowOverride ?? DateTime.now()).weekday;
    _bunkWeekday = wd >= 1 && wd <= 6 ? wd : 1;
    _tickTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _nickCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _ensureFormSeeded(AppState state, AppController ctrl) {
    if (_initializedForm) return;
    _initializedForm = true;
    final my = state.duoState.myProfile;
    _nickCtrl.text = my?.nickname ?? ctrl.defaultDuoNickname;
    _stayMode = my?.stayMode ?? (state.preferences.isDayScholar ? 'D' : 'H');
    _cutoffMin = my?.cutoffMin;
    _shareRooms = my?.shareRooms ?? false;
  }

  String _formatCutoff(int? min, {required bool use24Hour}) {
    if (min == null) return 'Not set';
    return DuoEngine.formatMinutes(min, use24Hour: use24Hour);
  }

  Future<void> _pickCutoffTime(
    BuildContext context, {
    required int? initial,
    required ValueChanged<int?> onSelected,
  }) async {
    final initTime = initial != null
        ? TimeOfDay(hour: initial ~/ 60, minute: initial % 60)
        : TimeOfDay(
            hour: _stayMode == 'H' ? 20 : 16,
            minute: _stayMode == 'H' ? 30 : 40,
          );
    final picked = await showTimePicker(context: context, initialTime: initTime);
    if (picked != null) {
      onSelected(picked.hour * 60 + picked.minute);
    }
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
    var stay = my?.stayMode ?? (state.preferences.isDayScholar ? 'D' : 'H');
    int? cutoff = my?.cutoffMin;
    var share = my?.shareRooms ?? false;
    final use24 = state.preferences.use24HourTime;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isDark = CuPalette.isDark(ctx);
          final bg = isDark ? CuPalette.darkCard : CuPalette.lightCard;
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
                    const SizedBox(height: 14),
                    Text(
                      'Duo Settings',
                      style: TextStyle(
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
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _ChoicePill(
                            label: 'Hostel',
                            selected: stay == 'H',
                            onTap: () => setSheetState(() => stay = 'H'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ChoicePill(
                            label: 'Day Scholar',
                            selected: stay == 'D',
                            onTap: () => setSheetState(() => stay = 'D'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    CuGroupedCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      onTap: () => _pickCutoffTime(
                        ctx,
                        initial: cutoff,
                        onSelected: (v) => setSheetState(() => cutoff = v),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 18,
                            color: CuPalette.blue(ctx),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Curfew / Bus Cutoff',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: CuPalette.label(ctx),
                              ),
                            ),
                          ),
                          Text(
                            _formatCutoff(cutoff, use24Hour: use24),
                            style: TextStyle(
                              fontSize: 13,
                              color: CuPalette.secondaryLabel(ctx),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          if (cutoff != null) ...[
                            const SizedBox(width: 6),
                            GestureDetector(
                              onTap: () => setSheetState(() => cutoff = null),
                              child: Icon(
                                Icons.close_rounded,
                                size: 17,
                                color: CuPalette.tertiaryLabel(ctx),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: const Text(
                        'Share room numbers',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        share
                            ? 'Partner sees your room during classes'
                            : 'Partner only sees "In class"',
                        style: TextStyle(
                          fontSize: 12,
                          color: CuPalette.secondaryLabel(ctx),
                        ),
                      ),
                      value: share,
                      onChanged: (v) => setSheetState(() => share = v),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () async {
                        await ctrl.updateDuoProfile(
                          nickname: nickController.text,
                          stayMode: stay,
                          cutoffMin: cutoff,
                          clearCutoff: cutoff == null,
                          shareRooms: share,
                        );
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                      },
                      child: const Text('Save Changes'),
                    ),
                    const SizedBox(height: 8),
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
        padding: EdgeInsets.fromLTRB(16, 6, 16, bottomPad),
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
            _buildUnpairedView(context, state, ctrl, duo, use24)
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
    bool use24,
  ) {
    final activeCode = duo.validActiveCode;
    final blue = CuPalette.blue(context);
    final green = CuPalette.green(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'PRIVATE 1-TO-1 SCHEDULE SYNC',
                style: CuType.kicker.copyWith(color: blue),
              ),
              const SizedBox(height: 6),
              Text(
                'Pair with one friend to see live free status, common breaks, and the best lecture to skip together.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.32,
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _nickCtrl,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: 'Your nickname',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _ChoicePill(
                      label: 'Hostel',
                      selected: _stayMode == 'H',
                      onTap: () => setState(() => _stayMode = 'H'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ChoicePill(
                      label: 'Day Scholar',
                      selected: _stayMode == 'D',
                      onTap: () => setState(() => _stayMode = 'D'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pickCutoffTime(
                  context,
                  initial: _cutoffMin,
                  onSelected: (v) => setState(() => _cutoffMin = v),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: CuPalette.secondaryFill(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.schedule_rounded, size: 17, color: blue),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Curfew / Bus Cutoff (optional)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: CuPalette.label(context),
                          ),
                        ),
                      ),
                      Text(
                        _formatCutoff(_cutoffMin, use24Hour: use24),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: CuPalette.secondaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Share room numbers',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _shareRooms
                      ? 'Shows your classroom code when busy'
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

        // Generate 6-digit code card
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Generate 6-Digit Code',
                style: CuType.rowTitle.copyWith(color: CuPalette.label(context)),
              ),
              const SizedBox(height: 4),
              Text(
                'Valid for 10 minutes. Zero UID or marks leave your device.',
                style: TextStyle(
                  fontSize: 12,
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              if (activeCode != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 16,
                  ),
                  decoration: BoxDecoration(
                    color: green.withValues(
                      alpha: CuPalette.isDark(context) ? 0.16 : 0.10,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      SelectableText(
                        activeCode.code.split('').join(' '),
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.5,
                          color: CuPalette.label(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 6),
                      _CodeExpiryCountdown(expiresAt: activeCode.expiresAt),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: activeCode.code));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Code copied')),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copy Code'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: state.duoBusy
                    ? null
                    : () => ctrl.generateDuoCode(
                          nickname: _nickCtrl.text,
                          stayMode: _stayMode,
                          cutoffMin: _cutoffMin,
                          shareRooms: _shareRooms,
                        ),
                icon: const Icon(Icons.key_rounded, size: 18),
                label: Text(
                  activeCode == null ? 'Generate 6-Digit Code' : 'Generate New Code',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Enter partner's code card
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Enter Partner's Code",
                style: CuType.rowTitle.copyWith(color: CuPalette.label(context)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  hintText: '6-digit code',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: state.duoBusy
                    ? null
                    : () => ctrl.redeemDuoCode(
                          code: _codeCtrl.text,
                          nickname: _nickCtrl.text,
                          stayMode: _stayMode,
                          cutoffMin: _cutoffMin,
                          shareRooms: _shareRooms,
                        ),
                child: const Text('Pair Duo'),
              ),
            ],
          ),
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
    final status = DuoEngine.resolvePartnerStatus(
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
    final timeLeft = DuoEngine.computeTimeLeftToday(
      now,
      duo.myProfile?.cutoffMin,
      partner.cutoffMin,
    );
    final bestBunk = DuoEngine.findBestBunkTogether(
      targetWeekday: _bunkWeekday,
      mySlots: mySlots,
      partnerSlots: partner.slots,
      myAttendance: state.snapshot?.attendance ?? const [],
      includeLabs: _includeLabs,
      targetPercent: state.preferences.targetAttendance,
    );

    final statusAccent = switch (status.kind) {
      PartnerPresenceKind.holiday => CuPalette.green(context),
      PartnerPresenceKind.freeNow => CuPalette.green(context),
      PartnerPresenceKind.inClass => CuPalette.blue(context),
      PartnerPresenceKind.doneForToday => CuPalette.secondaryLabel(context),
    };
    final syncedLabel = duo.lastSyncedAt != null
        ? 'Synced ${DateFormat(use24 ? 'HH:mm' : 'h:mm a').format(duo.lastSyncedAt!)}'
        : 'Cached locally';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Live Partner Status Hero
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          borderColor: statusAccent.withValues(
            alpha: CuPalette.isDark(context) ? 0.42 : 0.25,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      partner.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                  StatusPill(
                    label: partner.stayMode == 'D' ? 'Day Scholar' : 'Hostel',
                    color: statusAccent,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                status.headline,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: statusAccent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (status.subline != null && status.subline!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  status.subline!,
                  style: TextStyle(
                    fontSize: 13,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ],
              if (status.workingSaturdayNote != null) ...[
                const SizedBox(height: 8),
                StatusPill(
                  label: status.workingSaturdayNote!,
                  color: CuPalette.blue(context),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                syncedLabel,
                style: TextStyle(
                  fontSize: 11.5,
                  color: CuPalette.tertiaryLabel(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Curfew / Bus Countdown Pill
        if (timeLeft != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: CuPalette.orange(context).withValues(
                alpha: CuPalette.isDark(context) ? 0.16 : 0.10,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.timelapse_rounded,
                  size: 18,
                  color: CuPalette.orange(context),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Time left together today · ${DuoEngine.formatDuration(timeLeft.remainingMinutes)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: CuPalette.orange(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Text(
                  DuoEngine.formatMinutes(
                    timeLeft.effectiveCutoffMin,
                    use24Hour: use24,
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Common Breaks & Next Meetup Strip
        CuGroupedCard(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'COMMON BREAKS & NEXT MEETUP',
                style: CuType.kicker.copyWith(
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const SizedBox(height: 8),
              if (breaks.isHoliday)
                Text(
                  'Campus Holiday · ${breaks.holidayTitle ?? 'Free all day'}',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.green(context),
                  ),
                )
              else if (breaks.windows.isEmpty)
                Text(
                  'No overlapping 20m+ free windows today.',
                  style: TextStyle(
                    fontSize: 13,
                    color: CuPalette.secondaryLabel(context),
                  ),
                )
              else ...[
                if (breaks.nextMeetup != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: CuPalette.green(context).withValues(
                        alpha: CuPalette.isDark(context) ? 0.16 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      breaks.nextMeetup!.isActiveNow
                          ? 'Free together now · ${DuoEngine.formatDuration(breaks.nextMeetup!.minutesRemaining)} left (${DuoEngine.formatMinutes(breaks.nextMeetup!.startMin, use24Hour: use24)} – ${DuoEngine.formatMinutes(breaks.nextMeetup!.endMin, use24Hour: use24)})'
                          : 'Next meetup in ${DuoEngine.formatDuration(breaks.nextMeetup!.minutesUntilStart)} · ${DuoEngine.formatMinutes(breaks.nextMeetup!.startMin, use24Hour: use24)} – ${DuoEngine.formatMinutes(breaks.nextMeetup!.endMin, use24Hour: use24)}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: CuPalette.green(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    for (final w in breaks.windows)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: CuPalette.secondaryFill(context),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${DuoEngine.formatMinutes(w.startMin, use24Hour: use24)} – ${DuoEngine.formatMinutes(w.endMin, use24Hour: use24)} (${DuoEngine.formatDuration(w.durationMinutes)})',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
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
                                ? CuPalette.blue(context)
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
                                  ? Colors.white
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
                  'New free window: ${DuoEngine.formatMinutes(bestBunk.windowStartMin, use24Hour: use24)} – ${DuoEngine.formatMinutes(bestBunk.windowEndMin, use24Hour: use24)} (${DuoEngine.formatDuration(bestBunk.resultingGapMinutes)})',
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
                      label: '+${DuoEngine.formatDuration(bestBunk.extraMinutesGained)} gained',
                      color: CuPalette.blue(context),
                    ),
                    StatusPill(
                      label: bestBunk.hasAttendanceData
                          ? (bestBunk.isAttendanceSafe
                              ? 'Safe · ${bestBunk.projectedPercent!.toStringAsFixed(1)}%'
                              : 'Below ${bestBunk.goalPercent.round()}% · ${bestBunk.projectedPercent!.toStringAsFixed(1)}%')
                          : 'No attendance record',
                      color: !bestBunk.hasAttendanceData
                          ? CuPalette.secondaryLabel(context)
                          : (bestBunk.isAttendanceSafe
                              ? CuPalette.green(context)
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

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final blue = CuPalette.blue(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? blue : CuPalette.secondaryFill(context),
          borderRadius: BorderRadius.circular(11),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : CuPalette.label(context),
          ),
        ),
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
    if (diff.isNegative || diff.inSeconds <= 0) {
      return Text(
        'Expired',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: CuPalette.red(context),
        ),
      );
    }
    final m = diff.inMinutes;
    final s = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return Text(
      'Expires in $m:$s',
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: CuPalette.green(context),
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
