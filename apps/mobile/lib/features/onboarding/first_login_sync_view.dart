import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_db/local_db.dart';
import '../../app/theme.dart';
import '../../core/widgets/unify_logo.dart';
import '../../core/widgets/unify_motion.dart';

/// Interactive 4-card first-login setup shown continuously across all CUIMS
/// Phase-1 sync stages over a living 60fps AI-style flowing aurora mesh.
///
/// - **Unselected by default:** Every option starts visually neutral until the
///   user explicitly taps it. Subtle `Preferred` pill badges appear on
///   `75% (CU Min)`, `System`, and `10 min before` (Card 2 stays neutral).
/// - **Flowing Aurora Mesh:** Four soft overlapping radial orbs drift along
///   seamless `14s` Lissajous harmonics through Cobalt Blue → Electric Indigo →
///   Violet → Cyan/Teal → Emerald (static frame under `disableAnimations: true`).
/// - **Fluid Overlapping Card Transitions:** Outgoing cards glide left, scale
///   down, and fade quickly over the first 65% while incoming cards slide in
///   simultaneously with subtle scale-up and `28ms` option micro-stagger.
class FirstLoginSyncView extends StatefulWidget {
  const FirstLoginSyncView({
    super.key,
    required this.stage,
    required this.progress,
    this.phase1Complete = false,
    this.preferences = const AppPreferences(),
    this.onUpdatePreferences,
    this.onCompleteSetup,
  });

  final String stage;
  final double progress;
  final bool phase1Complete;
  final AppPreferences preferences;
  final ValueChanged<AppPreferences>? onUpdatePreferences;
  final VoidCallback? onCompleteSetup;

  @override
  State<FirstLoginSyncView> createState() => _FirstLoginSyncViewState();
}

class _FirstLoginSyncViewState extends State<FirstLoginSyncView>
    with SingleTickerProviderStateMixin {
  static const int _totalCards = 4;

  static const _auroraStops = <Color>[
    Color(0xFF1A6BFF), // Cobalt Blue
    Color(0xFF5B4BFF), // Electric Indigo
    Color(0xFF8F4DFF), // Violet
    Color(0xFF12C6D8), // Cyan / Teal
    Color(0xFF22D18A), // Emerald
  ];

  AnimationController? _auroraCtrl;
  bool _auroraStarted = false;

  int _cardIndex = 0;
  bool _userFinished = false;
  bool _advancing = false;
  Timer? _advanceTimer;

  // Explicit per-card selections — starts empty so zero options are pre-selected.
  final Map<int, String> _selectedByCard = <int, String>{};
  late AppPreferences _localPrefs = widget.preferences;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = isReducedMotion(context);
    if (reduced) {
      _auroraCtrl?.stop();
      _auroraCtrl?.value = 0.08;
      _auroraStarted = false;
    } else if (!_auroraStarted) {
      _auroraCtrl ??= AnimationController(
        vsync: this,
        duration: const Duration(seconds: 14),
      );
      _auroraCtrl!.repeat();
      _auroraStarted = true;
    }
  }

  @override
  void didUpdateWidget(covariant FirstLoginSyncView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.preferences != oldWidget.preferences) {
      _localPrefs = widget.preferences;
    }
    if (!oldWidget.phase1Complete && widget.phase1Complete && _userFinished) {
      widget.onCompleteSetup?.call();
    }
  }

  @override
  void dispose() {
    _advanceTimer?.cancel();
    _advanceTimer = null;
    _auroraCtrl?.dispose();
    super.dispose();
  }

  bool get _isReady => widget.phase1Complete || widget.progress >= 0.99;

  bool _effectiveIsLight(BuildContext context) {
    final pickedTheme = _selectedByCard[2];
    if (pickedTheme == 'theme_light') return true;
    if (pickedTheme == 'theme_dark' || pickedTheme == 'theme_amoled') {
      return false;
    }
    return !CuPalette.isDark(context);
  }

  static Color _sampleAuroraHue(double t) {
    final scaled = (t % 1.0) * _auroraStops.length;
    final i0 = scaled.floor() % _auroraStops.length;
    final i1 = (i0 + 1) % _auroraStops.length;
    final frac = scaled - scaled.floor();
    return Color.lerp(_auroraStops[i0], _auroraStops[i1], frac)!;
  }

  Color _cardAccent(BuildContext context, int index) {
    final isDark = CuPalette.isDark(context);
    return switch (index) {
      0 => CuPalette.blue(context),
      1 => CuPalette.indigoColor(context),
      2 => isDark ? const Color(0xFF64D2FF) : const Color(0xFF0A84FF),
      _ => CuPalette.green(context),
    };
  }

  String _syncLabel() {
    if (_isReady) return 'Workspace Ready ✓';
    final s = widget.stage.trim();
    if (s.isEmpty) return 'Verifying session…';
    final low = s.toLowerCase();
    if (low.contains('attendance')) return 'Syncing attendance…';
    if (low.contains('timetable') || low.contains('mapping')) {
      return 'Syncing timetable…';
    }
    if (low.contains('profile') ||
        low.contains('notice') ||
        low.contains('finaliz')) {
      return 'Finalizing workspace…';
    }
    if (low.contains('verifying') || low.contains('session')) {
      return 'Verifying session…';
    }
    return s;
  }

  void _finishCards() {
    if (_userFinished) return;
    setState(() {
      _userFinished = true;
      _advancing = false;
    });
    widget.onCompleteSetup?.call();
  }

  void _selectOption({
    required int cardIdx,
    required String optionKey,
    required AppPreferences nextPrefs,
    required bool reduced,
  }) {
    if (_advancing) return;
    HapticFeedback.lightImpact();
    setState(() {
      _localPrefs = nextPrefs;
      _selectedByCard[cardIdx] = optionKey;
      _advancing = true;
    });
    widget.onUpdatePreferences?.call(nextPrefs);

    _advanceTimer?.cancel();
    void stepNext() {
      if (!mounted) return;
      if (_cardIndex + 1 < _totalCards) {
        setState(() {
          _cardIndex += 1;
          _advancing = false;
        });
      } else {
        _finishCards();
      }
    }

    if (reduced) {
      stepNext();
    } else {
      _advanceTimer = Timer(const Duration(milliseconds: 190), stepNext);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = isReducedMotion(context);
    final isDark = CuPalette.isDark(context);
    final isLightBackdrop = _effectiveIsLight(context);
    final green = CuPalette.green(context);
    final activeAccent = _isReady && _userFinished
        ? green
        : _cardAccent(context, _cardIndex);
    final barValue = (_isReady ? 1.0 : widget.progress).clamp(0.10, 1.0);
    final showWaiting = _userFinished && !_isReady;
    final canvasColor =
        isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas;
    final auroraListenable =
        _auroraCtrl ?? const AlwaysStoppedAnimation<double>(0.08);

    return Container(
      color: canvasColor,
      width: double.infinity,
      height: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // TASK 1 — AI-Style Flowing Aurora Mesh Backdrop
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: auroraListenable,
                  builder: (_, __) => CustomPaint(
                    painter: _AuroraMeshPainter(
                      progress: reduced ? 0.08 : auroraListenable.value,
                      isLight: isLightBackdrop,
                      canvasColor: canvasColor,
                    ),
                  ),
                ),
              ),
            ),
          ),

          LayoutBuilder(
            builder: (_, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 34).clamp(0.0, double.infinity),
                ),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      // TOP — Dynamic-Island-style Live Sync Pill harmonized with live aurora hue
                      AnimatedBuilder(
                        animation: auroraListenable,
                        builder: (_, child) {
                          final liveHue = _sampleAuroraHue(
                            reduced ? 0.08 : auroraListenable.value,
                          );
                          final pillHue = _isReady ? green : liveHue;
                          return TweenAnimationBuilder<double>(
                            key: ValueKey('sync-pill-ready-$_isReady'),
                            tween: Tween<double>(
                              begin: reduced || !_isReady ? 1.0 : 0.94,
                              end: 1.0,
                            ),
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 340),
                            curve: Curves.easeOutBack,
                            builder: (_, scale, inner) => Transform.scale(
                              scale: scale,
                              child: inner,
                            ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: BackdropFilter(
                                  filter:
                                      ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                                  child: AnimatedContainer(
                                    duration: reduced
                                        ? Duration.zero
                                        : const Duration(milliseconds: 280),
                                    padding:
                                        const EdgeInsets.fromLTRB(12, 9, 14, 8),
                                    decoration: BoxDecoration(
                                      color: _isReady
                                          ? green.withValues(
                                              alpha: isDark ? 0.22 : 0.14,
                                            )
                                          : (isDark
                                              ? const Color(0xFF1C1C1E)
                                                  .withValues(alpha: 0.84)
                                              : Colors.white
                                                  .withValues(alpha: 0.86)),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: _isReady
                                            ? green.withValues(alpha: 0.50)
                                            : pillHue.withValues(
                                                alpha: isDark ? 0.30 : 0.22,
                                              ),
                                        width: 0.85,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: pillHue.withValues(
                                            alpha: _isReady
                                                ? (isDark ? 0.32 : 0.20)
                                                : (isDark ? 0.20 : 0.12),
                                          ),
                                          blurRadius: _isReady ? 22 : 18,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            UnifyLogoMark(
                                              size: 20,
                                              showSquircle: true,
                                              isBusy: !reduced && !_isReady,
                                            ),
                                            const SizedBox(width: 9),
                                            Flexible(
                                              child: Text(
                                                _syncLabel(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: _isReady
                                                      ? green
                                                      : CuPalette.label(context),
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          child: Container(
                                            height: 3,
                                            width: double.infinity,
                                            color: _isReady
                                                ? green.withValues(alpha: 0.25)
                                                : CuPalette.secondaryFill(
                                                    context,
                                                  ),
                                            alignment: Alignment.centerLeft,
                                            child: AnimatedFractionallySizedBox(
                                              duration: reduced
                                                  ? Duration.zero
                                                  : const Duration(
                                                      milliseconds: 340,
                                                    ),
                                              curve: Curves.easeOutCubic,
                                              widthFactor: barValue,
                                              child: Container(
                                                height: 3,
                                                decoration: BoxDecoration(
                                                  color: pillHue,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    999,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                      const Spacer(flex: 2),

                      if (showWaiting) ...[
                        UnifyLogoMark(
                          size: 76,
                          showSquircle: true,
                          isBusy: !reduced,
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Almost ready…',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: CuPalette.label(context),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _syncLabel(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ] else ...[
                        // TASK 2 — Fluid Overlapping Card-to-Card Transitions
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: ClipRect(
                            child: AnimatedSwitcher(
                              duration: reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 360),
                              reverseDuration: reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 360),
                              layoutBuilder: (currentChild, previousChildren) =>
                                  Stack(
                                alignment: Alignment.center,
                                children: [
                                  ...previousChildren,
                                  if (currentChild != null) currentChild,
                                ],
                              ),
                              transitionBuilder: (child, anim) {
                                if (reduced) return child;
                                final isIncoming = child.key ==
                                    ValueKey('setup-card-$_cardIndex');
                                if (isIncoming) {
                                  return AnimatedBuilder(
                                    animation: anim,
                                    child: child,
                                    builder: (_, c) {
                                      final t = Curves.easeOutExpo
                                          .transform(anim.value);
                                      return Opacity(
                                        opacity: t.clamp(0.0, 1.0),
                                        child: Transform.translate(
                                          offset: Offset((1.0 - t) * 56.0, 0),
                                          child: Transform.scale(
                                            scale: 0.96 + 0.04 * t,
                                            child: c,
                                          ),
                                        ),
                                      );
                                    },
                                  );
                                }
                                // Outgoing: glides left, scales down (1.0 -> 0.94),
                                // and fades out quickly over first 65% to avoid clash.
                                return AnimatedBuilder(
                                  animation: anim,
                                  child: child,
                                  builder: (_, c) {
                                    final u = (1.0 - anim.value).clamp(0.0, 1.0);
                                    final eased = Curves.easeInCubic.transform(u);
                                    final fade =
                                        (1.0 - (u / 0.65)).clamp(0.0, 1.0);
                                    return IgnorePointer(
                                      child: Opacity(
                                        opacity: fade,
                                        child: Transform.translate(
                                          offset: Offset(-eased * 56.0, 0),
                                          child: Transform.scale(
                                            scale: 1.0 - 0.06 * eased,
                                            child: c,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                              child: KeyedSubtree(
                                key: ValueKey('setup-card-$_cardIndex'),
                                child: _buildActiveCard(context, reduced),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Morphing Progress Pill Dots
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < _totalCards; i++)
                              AnimatedContainer(
                                duration: reduced
                                    ? Duration.zero
                                    : const Duration(milliseconds: 260),
                                curve: Curves.easeOutCubic,
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                width: i == _cardIndex ? 24 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: i == _cardIndex
                                      ? activeAccent
                                      : (i < _cardIndex
                                          ? activeAccent.withValues(alpha: 0.45)
                                          : CuPalette.secondaryFill(context)),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                          ],
                        ),
                      ],

                      const Spacer(flex: 3),

                      // Bottom action: Enter Unify → when Phase 1 finishes, or subtle Skip
                      if (_isReady && !showWaiting)
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: reduced ? 1.0 : 0.94,
                            end: 1.0,
                          ),
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 360),
                          curve: Curves.easeOutBack,
                          builder: (_, scale, child) => Transform.scale(
                            scale: scale,
                            child: child,
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    boxShadow: [
                                      BoxShadow(
                                        color: green.withValues(
                                          alpha: isDark ? 0.35 : 0.24,
                                        ),
                                        blurRadius: 18,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: SizedBox(
                                    height: 48,
                                    child: FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: green,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        elevation: 0,
                                      ),
                                      onPressed: _finishCards,
                                      child: const Text(
                                        'Enter Unify →',
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                TextButton(
                                  onPressed: _finishCards,
                                  child: Text(
                                    'Skip',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: CuPalette.secondaryLabel(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else if (!showWaiting)
                        TextButton(
                          onPressed: _finishCards,
                          child: Text(
                            'Skip',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: CuPalette.secondaryLabel(context),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveCard(BuildContext context, bool reduced) {
    final prefs = _localPrefs;
    final accent = _cardAccent(context, _cardIndex);
    final selectedId = _selectedByCard[_cardIndex];

    return switch (_cardIndex) {
      0 => _InteractiveSetupCard(
          kicker: 'STEP 1 OF 4',
          title: "What's your attendance target?",
          icon: Icons.flag_rounded,
          accent: accent,
          reduced: reduced,
          options: [
            _SetupOption(
              id: 'goal_75',
              label: '75% (CU Min)',
              isPreferred: true,
              selected: selectedId == 'goal_75',
              onTap: () => _selectOption(
                cardIdx: 0,
                optionKey: 'goal_75',
                nextPrefs: prefs.copyWith(targetAttendance: 75.0),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'goal_80',
              label: '80% (Safe)',
              selected: selectedId == 'goal_80',
              onTap: () => _selectOption(
                cardIdx: 0,
                optionKey: 'goal_80',
                nextPrefs: prefs.copyWith(targetAttendance: 80.0),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'goal_85',
              label: '85%',
              selected: selectedId == 'goal_85',
              onTap: () => _selectOption(
                cardIdx: 0,
                optionKey: 'goal_85',
                nextPrefs: prefs.copyWith(targetAttendance: 85.0),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'goal_90',
              label: '90%',
              selected: selectedId == 'goal_90',
              onTap: () => _selectOption(
                cardIdx: 0,
                optionKey: 'goal_90',
                nextPrefs: prefs.copyWith(targetAttendance: 90.0),
                reduced: reduced,
              ),
            ),
          ],
        ),
      1 => _InteractiveSetupCard(
          kicker: 'STEP 2 OF 4',
          title: 'Where do you stay?',
          icon: Icons.home_work_rounded,
          accent: accent,
          reduced: reduced,
          options: [
            _SetupOption(
              id: 'stay_boys',
              label: 'Boys Hostel',
              selected: selectedId == 'stay_boys',
              onTap: () => _selectOption(
                cardIdx: 1,
                optionKey: 'stay_boys',
                nextPrefs: prefs.copyWith(stayMode: 'boys'),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'stay_girls',
              label: 'Girls Hostel',
              selected: selectedId == 'stay_girls',
              onTap: () => _selectOption(
                cardIdx: 1,
                optionKey: 'stay_girls',
                nextPrefs: prefs.copyWith(stayMode: 'girls'),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'stay_day',
              label: 'Day Scholar',
              selected: selectedId == 'stay_day',
              onTap: () => _selectOption(
                cardIdx: 1,
                optionKey: 'stay_day',
                nextPrefs: prefs.copyWith(stayMode: 'dayScholar'),
                reduced: reduced,
              ),
            ),
          ],
        ),
      2 => _InteractiveSetupCard(
          kicker: 'STEP 3 OF 4',
          title: 'Choose your vibe',
          icon: Icons.palette_rounded,
          accent: accent,
          reduced: reduced,
          options: [
            _SetupOption(
              id: 'theme_amoled',
              label: 'AMOLED Black',
              selected: selectedId == 'theme_amoled',
              onTap: () => _selectOption(
                cardIdx: 2,
                optionKey: 'theme_amoled',
                nextPrefs: prefs.copyWith(themeChoice: AppThemeChoice.amoled),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'theme_dark',
              label: 'Dark',
              selected: selectedId == 'theme_dark',
              onTap: () => _selectOption(
                cardIdx: 2,
                optionKey: 'theme_dark',
                nextPrefs: prefs.copyWith(themeChoice: AppThemeChoice.dark),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'theme_light',
              label: 'Light',
              selected: selectedId == 'theme_light',
              onTap: () => _selectOption(
                cardIdx: 2,
                optionKey: 'theme_light',
                nextPrefs: prefs.copyWith(themeChoice: AppThemeChoice.light),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'theme_system',
              label: 'System',
              isPreferred: true,
              selected: selectedId == 'theme_system',
              onTap: () => _selectOption(
                cardIdx: 2,
                optionKey: 'theme_system',
                nextPrefs: prefs.copyWith(themeChoice: AppThemeChoice.system),
                reduced: reduced,
              ),
            ),
          ],
        ),
      _ => _InteractiveSetupCard(
          kicker: 'STEP 4 OF 4',
          title: 'Remind me before classes?',
          icon: Icons.notifications_active_rounded,
          accent: accent,
          reduced: reduced,
          options: [
            _SetupOption(
              id: 'rem_10',
              label: '10 min before',
              isPreferred: true,
              selected: selectedId == 'rem_10',
              onTap: () => _selectOption(
                cardIdx: 3,
                optionKey: 'rem_10',
                nextPrefs: prefs.copyWith(
                  classRemindersEnabled: true,
                  classReminderMinutes: 10,
                ),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'rem_15',
              label: '15 min before',
              selected: selectedId == 'rem_15',
              onTap: () => _selectOption(
                cardIdx: 3,
                optionKey: 'rem_15',
                nextPrefs: prefs.copyWith(
                  classRemindersEnabled: true,
                  classReminderMinutes: 15,
                ),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'rem_off',
              label: 'Off',
              selected: selectedId == 'rem_off',
              onTap: () => _selectOption(
                cardIdx: 3,
                optionKey: 'rem_off',
                nextPrefs: prefs.copyWith(classRemindersEnabled: false),
                reduced: reduced,
              ),
            ),
          ],
        ),
    };
  }
}

/// Lightweight 60fps AI-style flowing aurora mesh using 4 overlapping luminous
/// radial orbs on seamless `2*pi` Lissajous harmonics (zero jump on loop wrap).
class _AuroraMeshPainter extends CustomPainter {
  const _AuroraMeshPainter({
    required this.progress,
    required this.isLight,
    required this.canvasColor,
  });

  final double progress;
  final bool isLight;
  final Color canvasColor;

  static const _palette = <Color>[
    Color(0xFF1A6BFF), // Cobalt Blue
    Color(0xFF5B4BFF), // Electric Indigo
    Color(0xFF8F4DFF), // Violet
    Color(0xFF12C6D8), // Cyan / Teal
    Color(0xFF22D18A), // Emerald
  ];

  static Color _morphColor(double shift) {
    final scaled = (shift % 1.0) * _palette.length;
    final i0 = scaled.floor() % _palette.length;
    final i1 = (i0 + 1) % _palette.length;
    final frac = scaled - scaled.floor();
    return Color.lerp(_palette[i0], _palette[i1], frac)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = progress * 2.0 * math.pi;
    final minDim = size.shortestSide;
    final baseAlpha = isLight ? 0.16 : 0.27;

    final orbs = <(Offset center, double radius, Color color, double alpha)>[
      // Orb 1: upper-left figure-8 drift (Cobalt -> Indigo -> Violet)
      (
        Offset(
          size.width * (0.28 + 0.24 * math.sin(t)),
          size.height * (0.22 + 0.12 * math.sin(2 * t)),
        ),
        minDim * 0.92,
        _morphColor(progress),
        baseAlpha,
      ),
      // Orb 2: right-center counter Lissajous (Indigo -> Violet -> Cyan)
      (
        Offset(
          size.width * (0.76 + 0.20 * math.cos(t + 1.1)),
          size.height * (0.38 + 0.16 * math.sin(t + 0.4)),
        ),
        minDim * 0.86,
        _morphColor(progress + 0.26),
        baseAlpha * 0.92,
      ),
      // Orb 3: lower-left sweeping wave (Cyan -> Emerald -> Cobalt)
      (
        Offset(
          size.width * (0.24 + 0.26 * math.sin(t + 2.2)),
          size.height * (0.76 + 0.12 * math.cos(2 * t + 0.8)),
        ),
        minDim * 0.88,
        _morphColor(progress + 0.56),
        baseAlpha * 0.88,
      ),
      // Orb 4: lower-right soft ambient bloom (Emerald -> Cobalt -> Indigo)
      (
        Offset(
          size.width * (0.74 + 0.18 * math.cos(t + 3.4)),
          size.height * (0.78 + 0.13 * math.sin(t + 2.6)),
        ),
        minDim * 0.80,
        _morphColor(progress + 0.78),
        baseAlpha * 0.78,
      ),
    ];

    for (final (center, radius, color, alpha) in orbs) {
      final rect = Rect.fromCircle(center: center, radius: radius);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.35),
            canvasColor.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.46, 1.0],
        ).createShader(rect);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AuroraMeshPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isLight != isLight ||
      oldDelegate.canvasColor != canvasColor;
}

class _SetupOption {
  const _SetupOption({
    required this.id,
    required this.label,
    required this.selected,
    required this.onTap,
    this.isPreferred = false,
  });

  final String id;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool isPreferred;
}

class _InteractiveSetupCard extends StatefulWidget {
  const _InteractiveSetupCard({
    required this.kicker,
    required this.title,
    required this.icon,
    required this.accent,
    required this.reduced,
    required this.options,
  });

  final String kicker;
  final String title;
  final IconData icon;
  final Color accent;
  final bool reduced;
  final List<_SetupOption> options;

  @override
  State<_InteractiveSetupCard> createState() => _InteractiveSetupCardState();
}

class _InteractiveSetupCardState extends State<_InteractiveSetupCard>
    with SingleTickerProviderStateMixin {
  AnimationController? _staggerCtrl;

  @override
  void initState() {
    super.initState();
    if (!widget.reduced) {
      _staggerCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 380),
      )..forward();
    }
  }

  @override
  void didUpdateWidget(covariant _InteractiveSetupCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduced) {
      _staggerCtrl?.value = 1.0;
    } else {
      _staggerCtrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 380),
        value: 1.0,
      );
    }
  }

  @override
  void dispose() {
    _staggerCtrl?.dispose();
    super.dispose();
  }

  Widget _staggerItem(int slot, Widget child) {
    final ctrl = _staggerCtrl;
    if (widget.reduced || ctrl == null) return child;
    // Softer ~28ms micro-stagger (28 / 380 ≈ 0.074)
    final start = (slot * 0.074).clamp(0.0, 0.55);
    final end = (start + 0.45).clamp(0.0, 1.0);
    final anim = CurvedAnimation(
      parent: ctrl,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: anim,
      child: child,
      builder: (_, c) {
        final t = anim.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 8.0),
            child: c,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: CuPalette.cardBg(context).withValues(alpha: isDark ? 0.90 : 0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.72),
          width: 0.85,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.07),
            blurRadius: 26,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _staggerItem(
            0,
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: widget.accent.withValues(alpha: isDark ? 0.22 : 0.13),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(widget.icon, size: 19, color: widget.accent),
                ),
                const SizedBox(width: 10),
                Text(
                  widget.kicker,
                  style: CuType.kicker.copyWith(
                    fontSize: 10.5,
                    color: widget.accent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _staggerItem(
            1,
            Text(
              widget.title,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.35,
                height: 1.2,
                color: CuPalette.label(context),
              ),
            ),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < widget.options.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            _staggerItem(
              2 + i,
              _SetupOptionPill(
                label: widget.options[i].label,
                accent: widget.accent,
                selected: widget.options[i].selected,
                isPreferred: widget.options[i].isPreferred,
                reduced: widget.reduced,
                onTap: widget.options[i].onTap,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SetupOptionPill extends StatefulWidget {
  const _SetupOptionPill({
    required this.label,
    required this.accent,
    required this.selected,
    required this.isPreferred,
    required this.reduced,
    required this.onTap,
  });

  final String label;
  final Color accent;
  final bool selected;
  final bool isPreferred;
  final bool reduced;
  final VoidCallback onTap;

  @override
  State<_SetupOptionPill> createState() => _SetupOptionPillState();
}

class _SetupOptionPillState extends State<_SetupOptionPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final selected = widget.selected;
    final bg = selected
        ? widget.accent.withValues(alpha: isDark ? 0.24 : 0.13)
        : (isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7));
    final border = selected
        ? widget.accent
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.04));

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: (_pressed && !widget.reduced) ? 0.97 : 1.0,
        duration: widget.reduced
            ? Duration.zero
            : Duration(milliseconds: _pressed ? 85 : 150),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: AnimatedContainer(
          duration: widget.reduced
              ? Duration.zero
              : const Duration(milliseconds: 170),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: selected ? 1.4 : 0.7),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(
                        alpha: isDark ? 0.30 : 0.18,
                      ),
                      blurRadius: 14,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : const [],
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? widget.accent : CuPalette.label(context),
                  ),
                ),
              ),
              if (widget.isPreferred && !selected) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.055),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Preferred',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.1,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                ),
              ],
              AnimatedScale(
                scale: selected ? 1.0 : 0.0,
                duration: widget.reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 190),
                curve: Curves.easeOutBack,
                child: selected
                    ? Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 19,
                          color: widget.accent,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
