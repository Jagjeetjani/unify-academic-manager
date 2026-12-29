import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_db/local_db.dart';
import '../../app/theme.dart';
import '../../core/widgets/unify_logo.dart';
import '../../core/widgets/unify_motion.dart';

/// Interactive 4-card first-login setup view shown continuously across all
/// CUIMS Phase-1 sync stages.
///
/// - **Top:** Compact Dynamic-Island-style live sync pill with mini
///   `UnifyLogoMark`, single-line stage status, and slim progress bar.
/// - **Center:** 4 auto-shifting interactive setup cards (Attendance Target,
///   Hostel & Mess / Day Scholar, Live Theme Picker, Class Reminders) with
///   horizontal slide transitions, step dots, and a subtle `Skip` button.
/// - **Smart Handoff:**
///   - Finish/Skip before Phase 1 completes → shows centered `"Almost ready…"`.
///   - Phase 1 finishes mid-setup → turns top pill green (`Workspace Ready ✓`)
///     and illuminates **`Enter Unify →`** without interrupting the user.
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

class _FirstLoginSyncViewState extends State<FirstLoginSyncView> {
  static const int _totalCards = 4;

  int _cardIndex = 0;
  bool _userFinished = false;
  bool _advancing = false;
  String? _flashedOption;
  Timer? _advanceTimer;

  // Local mirror so standalone widget tests highlight selections smoothly
  // even without an external Riverpod store.
  late AppPreferences _localPrefs = widget.preferences;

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
    super.dispose();
  }

  bool get _isReady => widget.phase1Complete || widget.progress >= 0.99;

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
      _flashedOption = null;
    });
    widget.onCompleteSetup?.call();
  }

  void _selectOption({
    required String optionKey,
    required AppPreferences nextPrefs,
    required bool reduced,
  }) {
    if (_advancing) return;
    HapticFeedback.lightImpact();
    setState(() {
      _localPrefs = nextPrefs;
      _flashedOption = optionKey;
      _advancing = true;
    });
    widget.onUpdatePreferences?.call(nextPrefs);

    _advanceTimer?.cancel();
    void stepNext() {
      if (!mounted) return;
      if (_cardIndex + 1 < _totalCards) {
        setState(() {
          _cardIndex += 1;
          _flashedOption = null;
          _advancing = false;
        });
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
    final blue = CuPalette.blue(context);
    final green = CuPalette.green(context);
    final barValue = (_isReady ? 1.0 : widget.progress).clamp(0.10, 1.0);
    final showWaiting = _userFinished && !_isReady;

    return Container(
      color: isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas,
      width: double.infinity,
      height: double.infinity,
      child: LayoutBuilder(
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
                  // TOP — Dynamic-Island-style Live Sync Pill
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: AnimatedContainer(
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          padding: const EdgeInsets.fromLTRB(12, 9, 14, 8),
                          decoration: BoxDecoration(
                            color: _isReady
                                ? green.withValues(alpha: isDark ? 0.22 : 0.14)
                                : (isDark
                                    ? const Color(0xFF1C1C1E)
                                        .withValues(alpha: 0.88)
                                    : Colors.white.withValues(alpha: 0.90)),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _isReady
                                  ? green.withValues(alpha: 0.45)
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.12)
                                      : Colors.black.withValues(alpha: 0.06)),
                              width: 0.8,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.35 : 0.06,
                                ),
                                blurRadius: 16,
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
                                borderRadius: BorderRadius.circular(999),
                                child: Container(
                                  height: 3,
                                  width: double.infinity,
                                  color: _isReady
                                      ? green.withValues(alpha: 0.25)
                                      : CuPalette.secondaryFill(context),
                                  alignment: Alignment.centerLeft,
                                  child: AnimatedFractionallySizedBox(
                                    duration: reduced
                                        ? Duration.zero
                                        : const Duration(milliseconds: 340),
                                    curve: Curves.easeOutCubic,
                                    widthFactor: barValue,
                                    child: Container(
                                      height: 3,
                                      decoration: BoxDecoration(
                                        color: _isReady ? green : blue,
                                        borderRadius:
                                            BorderRadius.circular(999),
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
                    // CENTER — Auto-shifting 4-card interactive setup
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: ClipRect(
                        child: AnimatedSwitcher(
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 240),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, anim) {
                            if (reduced) return child;
                            final isIncoming =
                                child.key == ValueKey('setup-card-$_cardIndex');
                            final beginOffset = isIncoming
                                ? const Offset(0.18, 0)
                                : const Offset(-0.18, 0);
                            return FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: beginOffset,
                                  end: Offset.zero,
                                ).animate(anim),
                                child: child,
                              ),
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey('setup-card-$_cardIndex'),
                            child: _buildActiveCard(context, reduced),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // • • • • Step Dots
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _totalCards; i++)
                          AnimatedContainer(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: i == _cardIndex ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == _cardIndex
                                  ? blue
                                  : (i < _cardIndex
                                      ? blue.withValues(alpha: 0.45)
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
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 360),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 48,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: green,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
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
    );
  }

  Widget _buildActiveCard(BuildContext context, bool reduced) {
    final prefs = _localPrefs;
    final blue = CuPalette.blue(context);
    final green = CuPalette.green(context);
    final orange = CuPalette.orange(context);
    final indigo = CuPalette.indigoColor(context);

    return switch (_cardIndex) {
      0 => _InteractiveSetupCard(
          kicker: 'STEP 1 OF 4',
          title: "What's your attendance target?",
          icon: Icons.flag_rounded,
          accent: green,
          options: [
            _SetupOption(
              id: 'goal_75',
              label: '75% (CU Min)',
              selected: _flashedOption == 'goal_75' ||
                  (_flashedOption == null &&
                      prefs.targetAttendance.round() == 75),
              onTap: () => _selectOption(
                optionKey: 'goal_75',
                nextPrefs: prefs.copyWith(targetAttendance: 75.0),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'goal_80',
              label: '80% (Safe)',
              selected: _flashedOption == 'goal_80' ||
                  (_flashedOption == null &&
                      prefs.targetAttendance.round() == 80),
              onTap: () => _selectOption(
                optionKey: 'goal_80',
                nextPrefs: prefs.copyWith(targetAttendance: 80.0),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'goal_85',
              label: '85%',
              selected: _flashedOption == 'goal_85' ||
                  (_flashedOption == null &&
                      prefs.targetAttendance.round() == 85),
              onTap: () => _selectOption(
                optionKey: 'goal_85',
                nextPrefs: prefs.copyWith(targetAttendance: 85.0),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'goal_90',
              label: '90%',
              selected: _flashedOption == 'goal_90' ||
                  (_flashedOption == null &&
                      prefs.targetAttendance.round() == 90),
              onTap: () => _selectOption(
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
          accent: orange,
          options: [
            _SetupOption(
              id: 'stay_boys',
              label: 'Boys Hostel',
              selected: _flashedOption == 'stay_boys' ||
                  (_flashedOption == null && prefs.stayMode == 'boys'),
              onTap: () => _selectOption(
                optionKey: 'stay_boys',
                nextPrefs: prefs.copyWith(stayMode: 'boys'),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'stay_girls',
              label: 'Girls Hostel',
              selected: _flashedOption == 'stay_girls' ||
                  (_flashedOption == null && prefs.stayMode == 'girls'),
              onTap: () => _selectOption(
                optionKey: 'stay_girls',
                nextPrefs: prefs.copyWith(stayMode: 'girls'),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'stay_day',
              label: 'Day Scholar',
              selected: _flashedOption == 'stay_day' ||
                  (_flashedOption == null && prefs.stayMode == 'dayScholar'),
              onTap: () => _selectOption(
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
          accent: indigo,
          options: [
            _SetupOption(
              id: 'theme_amoled',
              label: 'AMOLED Black',
              selected: _flashedOption == 'theme_amoled' ||
                  (_flashedOption == null &&
                      prefs.themeChoice == AppThemeChoice.amoled),
              onTap: () => _selectOption(
                optionKey: 'theme_amoled',
                nextPrefs: prefs.copyWith(themeChoice: AppThemeChoice.amoled),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'theme_dark',
              label: 'Dark',
              selected: _flashedOption == 'theme_dark' ||
                  (_flashedOption == null &&
                      prefs.themeChoice == AppThemeChoice.dark),
              onTap: () => _selectOption(
                optionKey: 'theme_dark',
                nextPrefs: prefs.copyWith(themeChoice: AppThemeChoice.dark),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'theme_light',
              label: 'Light',
              selected: _flashedOption == 'theme_light' ||
                  (_flashedOption == null &&
                      prefs.themeChoice == AppThemeChoice.light),
              onTap: () => _selectOption(
                optionKey: 'theme_light',
                nextPrefs: prefs.copyWith(themeChoice: AppThemeChoice.light),
                reduced: reduced,
              ),
            ),
            _SetupOption(
              id: 'theme_system',
              label: 'System',
              selected: _flashedOption == 'theme_system' ||
                  (_flashedOption == null &&
                      prefs.themeChoice == AppThemeChoice.system),
              onTap: () => _selectOption(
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
          accent: blue,
          options: [
            _SetupOption(
              id: 'rem_10',
              label: '10 min before',
              selected: _flashedOption == 'rem_10' ||
                  (_flashedOption == null &&
                      prefs.classRemindersEnabled &&
                      prefs.classReminderMinutes == 10),
              onTap: () => _selectOption(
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
              selected: _flashedOption == 'rem_15' ||
                  (_flashedOption == null &&
                      prefs.classRemindersEnabled &&
                      prefs.classReminderMinutes == 15),
              onTap: () => _selectOption(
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
              selected: _flashedOption == 'rem_off' ||
                  (_flashedOption == null && !prefs.classRemindersEnabled),
              onTap: () => _selectOption(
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

class _SetupOption {
  const _SetupOption({
    required this.id,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String id;
  final String label;
  final bool selected;
  final VoidCallback onTap;
}

class _InteractiveSetupCard extends StatelessWidget {
  const _InteractiveSetupCard({
    required this.kicker,
    required this.title,
    required this.icon,
    required this.accent,
    required this.options,
  });

  final String kicker;
  final String title;
  final IconData icon;
  final Color accent;
  final List<_SetupOption> options;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final reduced = isReducedMotion(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: CuPalette.cardBg(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.05),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.06),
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
              reduced: reduced,
              onTap: options[i].onTap,
            ),
          ],
        ],
      ),
    );
  }
}

class _SetupOptionPill extends StatelessWidget {
  const _SetupOptionPill({
    required this.label,
    required this.accent,
    required this.selected,
    required this.reduced,
    required this.onTap,
  });

  final String label;
  final Color accent;
  final bool selected;
  final bool reduced;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final bg = selected
        ? accent.withValues(alpha: isDark ? 0.26 : 0.14)
        : (isDark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7));
    final border = selected
        ? accent
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.04));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: selected ? 1.4 : 0.7),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? accent : CuPalette.label(context),
                  ),
                ),
              ),
              if (selected)
                Icon(Icons.check_circle_rounded, size: 19, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}
