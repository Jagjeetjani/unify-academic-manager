import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_db/local_db.dart';
import '../../app/theme.dart';
import '../../core/widgets/unify_logo.dart';
import '../../core/widgets/unify_motion.dart';

/// Zero-jump, 60Hz-smooth interactive 4-card first-login setup shown across
/// CUIMS Phase-1 sync stages over a tightly scoped flowing AI aurora backdrop.
///
/// - **Frame-0 Pinned Chrome:** Top Dynamic-Island sync pill, continuous
///   step-dot rail, and `Skip` action sit strictly outside the fixed-height
///   card slot and never shift vertically (`0.0dp`) across 3- and 4-option cards.
/// - **Single-Axis `PageView` Track:** One non-scrollable `PageView` driven by
///   `PageController` (`380ms`, `Cubic(0.22, 1.0, 0.36, 1.0)`) moves cards on a
///   unified horizontal rail with continuous scale (`0.97 ↔ 1.0`) and opacity
///   plus frame-for-frame step-dot morphing.
/// - **Scoped Aurora Repaints:** `_AuroraMeshPainter` sits in its own
///   `RepaintBoundary`, and `AnimatedBuilder` wraps ONLY the aurora painter
///   and the sync pill's accent indicator so the 4 setup cards never rebuild on
///   aurora ticks.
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
    with TickerProviderStateMixin {
  static const int _totalCards = 4;

  // Comfortable height for a 4-option card (including 2-line headings & larger
  // accessibility/test fonts) so 3- and 4-option pages share the exact same
  // slot height (zero vertical jump on step dots / Skip / pill).
  static const double _cardSlotHeight = 416.0;

  static const _auroraStops = <Color>[
    Color(0xFF1A6BFF), // Cobalt Blue
    Color(0xFF5B4BFF), // Electric Indigo
    Color(0xFF8F4DFF), // Violet
    Color(0xFF12C6D8), // Cyan / Teal
    Color(0xFF22D18A), // Emerald
  ];

  final PageController _pageCtrl = PageController();
  AnimationController? _auroraCtrl;
  AnimationController? _card1Ctrl;
  bool _auroraStarted = false;
  bool _card1Initialized = false;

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
      _card1Ctrl?.value = 1.0;
      _card1Initialized = true;
    } else {
      if (!_auroraStarted) {
        _auroraCtrl ??= AnimationController(
          vsync: this,
          duration: const Duration(seconds: 14),
        );
        _auroraCtrl!.repeat();
        _auroraStarted = true;
      }
      if (!_card1Initialized) {
        _card1Ctrl ??= AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 320),
        )..forward();
        _card1Initialized = true;
      }
    }
  }

  @override
  void didUpdateWidget(covariant FirstLoginSyncView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.preferences != oldWidget.preferences) {
      _localPrefs = widget.preferences;
    }
    if (!oldWidget.phase1Complete && widget.phase1Complete && _userFinished) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onCompleteSetup?.call();
      });
    }
  }

  @override
  void dispose() {
    _advanceTimer?.cancel();
    _advanceTimer = null;
    _pageCtrl.dispose();
    _auroraCtrl?.dispose();
    _card1Ctrl?.dispose();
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
      final nextIdx = cardIdx + 1;
      if (nextIdx < _totalCards) {
        setState(() {
          _cardIndex = nextIdx;
          _advancing = false;
        });
        if (reduced || !_pageCtrl.hasClients) {
          if (_pageCtrl.hasClients) _pageCtrl.jumpToPage(nextIdx);
        } else {
          _pageCtrl.animateToPage(
            nextIdx,
            duration: const Duration(milliseconds: 380),
            curve: kUnifyGlideCurve,
          );
        }
      } else {
        _finishCards();
      }
    }

    if (reduced) {
      stepNext();
    } else {
      _advanceTimer = Timer(const Duration(milliseconds: 160), stepNext);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = isReducedMotion(context);
    final isDark = CuPalette.isDark(context);
    final isLightBackdrop = _effectiveIsLight(context);
    final green = CuPalette.green(context);
    final barValue = (_isReady ? 1.0 : widget.progress).clamp(0.10, 1.0);
    final showWaiting = _userFinished && !_isReady;
    final canvasColor =
        isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas;
    final auroraListenable =
        _auroraCtrl ?? const AlwaysStoppedAnimation<double>(0.08);
    final card1Anim = _card1Ctrl ?? const AlwaysStoppedAnimation<double>(1.0);

    return Container(
      color: canvasColor,
      width: double.infinity,
      height: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Tightly scoped GPU aurora layer (never rebuilds cards or PageView)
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
            builder: (_, constraints) {
              // Fixed slot comfortably fits 4-option cards at 1.0x (416dp, zero
              // jump across cards) and expands cleanly for larger textScaler.
              final textScale =
                  MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5);
              final targetSlot = _cardSlotHeight + (textScale - 1.0) * 260.0;
              final maxSafeSlot =
                  (constraints.maxHeight - 175.0).clamp(290.0, targetSlot);
              final slotHeight = math.min(targetSlot, maxSafeSlot);

              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 34)
                        .clamp(0.0, double.infinity),
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        // TOP CHROME (Frame-0 pinned) — Dynamic-Island Sync Pill
                        _AuroraSyncPill(
                          label: _syncLabel(),
                          barValue: barValue,
                          isReady: _isReady,
                          reduced: reduced,
                          isDark: isDark,
                          green: green,
                          auroraListenable: auroraListenable,
                        ),

                        const Spacer(flex: 2),

                        // FIXED-HEIGHT CENTER SLOT (0.0dp vertical shift across all 4 cards)
                        SizedBox(
                          height: slotHeight,
                          width: double.infinity,
                          child: showWaiting
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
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
                                          color:
                                              CuPalette.secondaryLabel(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : Align(
                                  alignment: Alignment.center,
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 380),
                                    child: AnimatedBuilder(
                                      animation: card1Anim,
                                      builder: (_, child) {
                                        final settled = reduced ||
                                            _cardIndex > 0 ||
                                            card1Anim.value >= 0.999;
                                        final t = settled
                                            ? 1.0
                                            : kUnifyGlideCurve
                                                .transform(card1Anim.value);
                                        // Keep tree depth identical across all frames so
                                        // PageView never remounts or double-attaches its
                                        // PageController when Card 1 finishes gliding in.
                                        return Opacity(
                                          opacity: t.clamp(0.0, 1.0),
                                          child: Transform.translate(
                                            offset: Offset(
                                              0,
                                              (1.0 - t) * 10.0,
                                            ),
                                            child: Transform.scale(
                                              scale: 0.985 + 0.015 * t,
                                              child: child,
                                            ),
                                          ),
                                        );
                                      },
                                      child: PageView.builder(
                                        controller: _pageCtrl,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        itemCount: _totalCards,
                                        itemBuilder: (ctx, index) =>
                                            RepaintBoundary(
                                          child: AnimatedBuilder(
                                            animation: _pageCtrl,
                                            child: Center(
                                              child: SingleChildScrollView(
                                                child: _buildCardForIndex(
                                                  ctx,
                                                  index,
                                                  reduced,
                                                ),
                                              ),
                                            ),
                                            builder: (_, cardChild) {
                                              if (reduced) return cardChild!;
                                              final page = _pageCtrl
                                                      .hasClients &&
                                                  _pageCtrl.position
                                                      .haveDimensions
                                                  ? (_pageCtrl.page ??
                                                      _cardIndex.toDouble())
                                                  : _cardIndex.toDouble();
                                              final dist =
                                                  (page - index).abs().clamp(
                                                        0.0,
                                                        1.0,
                                                      );
                                              final scale =
                                                  1.0 - 0.03 * dist; // 1.0 -> 0.97
                                              final opacity = (1.0 - 0.38 * dist)
                                                  .clamp(0.0, 1.0);
                                              return Opacity(
                                                opacity: opacity,
                                                child: Transform.scale(
                                                  scale: scale,
                                                  child: cardChild,
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                        ),

                        const SizedBox(height: 18),

                        // FRAME-0 PINNED STEP DOTS — synced continuously to PageController.page
                        SizedBox(
                          height: 10,
                          child: showWaiting
                              ? const SizedBox.shrink()
                              : AnimatedBuilder(
                                  animation: _pageCtrl,
                                  builder: (ctx, _) {
                                    final page = _pageCtrl.hasClients &&
                                            _pageCtrl.position.haveDimensions
                                        ? (_pageCtrl.page ??
                                            _cardIndex.toDouble())
                                        : _cardIndex.toDouble();
                                    final inactive =
                                        CuPalette.secondaryFill(ctx);
                                    final baseIdx = page.floor().clamp(
                                          0,
                                          _totalCards - 1,
                                        );
                                    final nextIdx = (baseIdx + 1).clamp(
                                      0,
                                      _totalCards - 1,
                                    );
                                    final blendColor = Color.lerp(
                                      _cardAccent(ctx, baseIdx),
                                      _cardAccent(ctx, nextIdx),
                                      (page - baseIdx).clamp(0.0, 1.0),
                                    )!;
                                    final activeTint =
                                        _isReady && _userFinished
                                            ? green
                                            : blendColor;

                                    return Row(
                                      key: const ValueKey('setup-step-dots'),
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        for (var i = 0; i < _totalCards; i++)
                                          () {
                                            final closeness = (1.0 -
                                                    (page - i).abs())
                                                .clamp(0.0, 1.0);
                                            final width = 6.0 + 18.0 * closeness;
                                            final color = i < page
                                                ? activeTint.withValues(
                                                    alpha: 0.45 +
                                                        0.55 * closeness,
                                                  )
                                                : Color.lerp(
                                                    inactive,
                                                    activeTint,
                                                    closeness,
                                                  )!;
                                            return Container(
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 4,
                                              ),
                                              width: width,
                                              height: 6,
                                              decoration: BoxDecoration(
                                                color: color,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                            );
                                          }(),
                                      ],
                                    );
                                  },
                                ),
                        ),

                        const Spacer(flex: 3),

                        // BOTTOM CHROME (Frame-0 pinned) — Skip or Enter Unify →
                        SizedBox(
                          height: 100,
                          child: showWaiting
                              ? const SizedBox.shrink()
                              : Align(
                                  alignment: Alignment.bottomCenter,
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 360),
                                    child: _isReady
                                        ? Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              DecoratedBox(
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: green.withValues(
                                                        alpha: isDark
                                                            ? 0.32
                                                            : 0.22,
                                                      ),
                                                      blurRadius: 16,
                                                      offset:
                                                          const Offset(0, 6),
                                                    ),
                                                  ],
                                                ),
                                                child: SizedBox(
                                                  height: 48,
                                                  child: FilledButton(
                                                    style:
                                                        FilledButton.styleFrom(
                                                      backgroundColor: green,
                                                      foregroundColor:
                                                          Colors.white,
                                                      shape:
                                                          RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(14),
                                                      ),
                                                      elevation: 0,
                                                    ),
                                                    onPressed: _finishCards,
                                                    child: const Text(
                                                      'Enter Unify →',
                                                      style: TextStyle(
                                                        fontSize: 15.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              TextButton(
                                                onPressed: _finishCards,
                                                child: Text(
                                                  'Skip',
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: CuPalette
                                                        .secondaryLabel(
                                                      context,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : TextButton(
                                            onPressed: _finishCards,
                                            child: Text(
                                              'Skip',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: CuPalette.secondaryLabel(
                                                  context,
                                                ),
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
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCardForIndex(BuildContext context, int index, bool reduced) {
    final prefs = _localPrefs;
    final accent = _cardAccent(context, index);
    final selectedId = _selectedByCard[index];

    return switch (index) {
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

/// Top Dynamic-Island sync pill with aurora-harmonized border and progress bar.
/// `AnimatedBuilder` is scoped tightly to the accent indicator so static pill
/// blur geometry and outer layout never rebuild per tick.
class _AuroraSyncPill extends StatelessWidget {
  const _AuroraSyncPill({
    required this.label,
    required this.barValue,
    required this.isReady,
    required this.reduced,
    required this.isDark,
    required this.green,
    required this.auroraListenable,
  });

  final String label;
  final double barValue;
  final bool isReady;
  final bool reduced;
  final bool isDark;
  final Color green;
  final Animation<double> auroraListenable;

  @override
  Widget build(BuildContext context) {
    final pillFill = isReady
        ? green.withValues(alpha: isDark ? 0.22 : 0.14)
        : (isDark
            ? const Color(0xFF1C1C1E).withValues(alpha: 0.84)
            : Colors.white.withValues(alpha: 0.86));

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.08),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 9, 14, 8),
                decoration: BoxDecoration(
                  color: pillFill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isReady
                        ? green.withValues(alpha: 0.50)
                        : (isDark
                            ? Colors.white.withValues(alpha: 0.14)
                            : Colors.black.withValues(alpha: 0.06)),
                    width: 0.85,
                  ),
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
                          isBusy: !reduced && !isReady,
                        ),
                        const SizedBox(width: 9),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: isReady ? green : CuPalette.label(context),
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
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        height: 3,
                        width: double.infinity,
                        color: isReady
                            ? green.withValues(alpha: 0.25)
                            : CuPalette.secondaryFill(context),
                        alignment: Alignment.centerLeft,
                        child: AnimatedBuilder(
                          animation: auroraListenable,
                          builder: (_, __) {
                            final hue = isReady
                                ? green
                                : _FirstLoginSyncViewState._sampleAuroraHue(
                                    reduced ? 0.08 : auroraListenable.value,
                                  );
                            return AnimatedFractionallySizedBox(
                              duration: reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 300),
                              curve: kUnifyGlideCurve,
                              widthFactor: barValue,
                              child: Container(
                                height: 3,
                                decoration: BoxDecoration(
                                  color: hue,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lightweight 60fps AI-style flowing aurora mesh using 3 large soft radial
/// orbs on seamless `2*pi` Lissajous harmonics (minimal overdraw, static under
/// `disableAnimations: true`).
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
    final baseAlpha = isLight ? 0.15 : 0.25;

    final orbs = <(Offset center, double radius, Color color, double alpha)>[
      (
        Offset(
          size.width * (0.28 + 0.24 * math.sin(t)),
          size.height * (0.22 + 0.12 * math.sin(2 * t)),
        ),
        minDim * 0.88,
        _morphColor(progress),
        baseAlpha,
      ),
      (
        Offset(
          size.width * (0.76 + 0.20 * math.cos(t + 1.1)),
          size.height * (0.40 + 0.15 * math.sin(t + 0.4)),
        ),
        minDim * 0.82,
        _morphColor(progress + 0.32),
        baseAlpha * 0.90,
      ),
      (
        Offset(
          size.width * (0.34 + 0.26 * math.sin(t + 2.3)),
          size.height * (0.78 + 0.11 * math.cos(2 * t + 0.9)),
        ),
        minDim * 0.86,
        _morphColor(progress + 0.64),
        baseAlpha * 0.85,
      ),
    ];

    for (final (center, radius, color, alpha) in orbs) {
      final rect = Rect.fromCircle(center: center, radius: radius);
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.32),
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

/// Solid iOS setup sheet card — zero competing option row stagger during horizontal
/// `PageView` glides so each card travels as one calm, cohesive surface.
class _InteractiveSetupCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: CuPalette.cardBg(context).withValues(alpha: isDark ? 0.92 : 0.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.72),
          width: 0.85,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.06),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.22 : 0.13),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: accent),
              ),
              const SizedBox(width: 10),
              Text(
                kicker,
                style: CuType.kicker.copyWith(
                  fontSize: 10.5,
                  color: accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.35,
              height: 1.2,
              color: CuPalette.label(context),
            ),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            _SetupOptionPill(
              label: options[i].label,
              accent: accent,
              selected: options[i].selected,
              isPreferred: options[i].isPreferred,
              reduced: reduced,
              onTap: options[i].onTap,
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
        scale: (_pressed && !widget.reduced) ? 0.98 : 1.0,
        duration: widget.reduced
            ? Duration.zero
            : Duration(milliseconds: _pressed ? 70 : 120),
        curve: kUnifyGlideCurve,
        child: AnimatedContainer(
          duration: widget.reduced
              ? Duration.zero
              : const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: selected ? 1.4 : 0.7),
            // Keep BoxShadow blurRadius completely static (only tint alpha changes)
            // so zero per-frame shadow blur rasterization stalls happen on iOS.
            boxShadow: [
              BoxShadow(
                color: widget.accent.withValues(
                  alpha: selected ? (isDark ? 0.28 : 0.16) : 0.0,
                ),
                blurRadius: 12,
                offset: const Offset(0, 3),
              ),
            ],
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
                    : const Duration(milliseconds: 140),
                curve: kUnifyGlideCurve,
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
