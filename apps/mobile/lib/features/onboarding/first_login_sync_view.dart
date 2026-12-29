import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_logo.dart';
import '../../core/widgets/unify_motion.dart';

/// Engaging full-screen Unify setup view shown during initial CUIMS login while
/// Phase 1 (profile, attendance, timetable) loads. Respects reduced-motion
/// preferences so widget tests settle cleanly with zero hanging timers.
class FirstLoginSyncView extends StatefulWidget {
  const FirstLoginSyncView({
    super.key,
    required this.stage,
    required this.progress,
  });

  final String stage;
  final double progress;

  @override
  State<FirstLoginSyncView> createState() => _FirstLoginSyncViewState();
}

class _FirstLoginSyncViewState extends State<FirstLoginSyncView> {
  static const List<String> _tips = [
    'Swipe the Home card to preview your next class or meal.',
    'Tap the QR button anytime for your instant Mess Pass.',
    'Tap any class card to see attendance bunk impact.',
    'Credentials stay encrypted strictly on this device.',
    'Use Attendance → Predictor to plan up to 30 days ahead.',
  ];

  Timer? _tipTimer;
  int _tipIndex = 0;
  bool _timerStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = isReducedMotion(context);
    if (!reduced && !_timerStarted) {
      _timerStarted = true;
      _tipTimer = Timer.periodic(const Duration(milliseconds: 3500), (_) {
        if (!mounted) return;
        setState(() => _tipIndex = (_tipIndex + 1) % _tips.length);
      });
    } else if (reduced && _tipTimer != null) {
      _tipTimer?.cancel();
      _tipTimer = null;
      _timerStarted = false;
    }
  }

  @override
  void dispose() {
    _tipTimer?.cancel();
    _tipTimer = null;
    super.dispose();
  }

  int _resolveActiveStep(String rawStage, double progress) {
    final s = rawStage.toLowerCase();
    if (progress >= 0.99) return 3;
    if (s.contains('loading') ||
        s.contains('syncing') ||
        s.contains('attendance') ||
        s.contains('timetable') ||
        s.contains('classes') ||
        s.contains('profile') ||
        s.contains('done') ||
        progress >= 0.40) {
      return 2;
    }
    if (s.contains('verifying') ||
        s.contains('solving') ||
        s.contains('captcha') ||
        s.contains('password') ||
        s.contains('session') ||
        progress >= 0.22) {
      return 1;
    }
    return 0;
  }

  String _cleanSubtitle(String rawStage, int activeStep) {
    final trimmed = rawStage.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return switch (activeStep) {
      0 => 'Connecting to CUIMS…',
      1 => 'Verifying session…',
      _ => "Loading today's classes & attendance…",
    };
  }

  @override
  Widget build(BuildContext context) {
    final reduced = isReducedMotion(context);
    final isDark = CuPalette.isDark(context);
    final blue = CuPalette.blue(context);
    final green = CuPalette.green(context);
    final activeStep = _resolveActiveStep(widget.stage, widget.progress);
    final barValue = widget.progress.clamp(0.08, 1.0);

    const steps = [
      'Connecting to CUIMS',
      'Verifying session',
      "Loading today's classes & attendance",
    ];

    return Container(
      color: isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas,
      width: double.infinity,
      height: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        children: [
          const Spacer(flex: 2),
          UnifyLogoMark(
            size: 76,
            showSquircle: true,
            isBusy: !reduced,
          ),
          const SizedBox(height: 18),
          Text(
            'Setting up Unify',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: CuPalette.label(context),
            ),
          ),
          const SizedBox(height: 5),
          AnimatedSwitcher(
            duration:
                reduced ? Duration.zero : const Duration(milliseconds: 220),
            child: Text(
              _cleanSubtitle(widget.stage, activeStep),
              key: ValueKey('sync-sub-$activeStep-${widget.stage}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
          ),
          const SizedBox(height: 22),
          // Smooth stepped progress track
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 6,
                width: double.infinity,
                color: CuPalette.secondaryFill(context),
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0.08, end: barValue),
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 340),
                  curve: Curves.easeOutCubic,
                  builder: (_, val, __) => FractionallySizedBox(
                    widthFactor: val.clamp(0.0, 1.0),
                    heightFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [blue, const Color(0xFF5856D6)],
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          // 3-step animated checklist card
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: CuInsetGroupedList(
              dividerIndent: 46,
              children: [
                for (var i = 0; i < steps.length; i++)
                  _SetupStepRow(
                    label: steps[i],
                    isDone: i < activeStep,
                    isActive: i == activeStep,
                    reduced: reduced,
                    activeColor: blue,
                    doneColor: green,
                  ),
              ],
            ),
          ),
          const Spacer(flex: 3),
          // Rotating campus tip fading every 3.5s
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'TIP',
                  style: CuType.kicker.copyWith(
                    fontSize: 10.5,
                    color: CuPalette.tertiaryLabel(context),
                  ),
                ),
                const SizedBox(height: 4),
                AnimatedSwitcher(
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 400),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  child: Text(
                    _tips[_tipIndex],
                    key: ValueKey('setup-tip-$_tipIndex'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

class _SetupStepRow extends StatelessWidget {
  const _SetupStepRow({
    required this.label,
    required this.isDone,
    required this.isActive,
    required this.reduced,
    required this.activeColor,
    required this.doneColor,
  });

  final String label;
  final bool isDone;
  final bool isActive;
  final bool reduced;
  final Color activeColor;
  final Color doneColor;

  @override
  Widget build(BuildContext context) {
    final textColor = isDone
        ? CuPalette.label(context)
        : isActive
            ? CuPalette.label(context)
            : CuPalette.tertiaryLabel(context);

    Widget leading;
    if (isDone) {
      leading = Icon(
        Icons.check_circle_rounded,
        key: const ValueKey('done'),
        size: 20,
        color: doneColor,
      );
    } else if (isActive) {
      leading = reduced
          ? Container(
              key: const ValueKey('active-static'),
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: activeColor,
                shape: BoxShape.circle,
              ),
            )
          : SizedBox(
              key: const ValueKey('active-spin'),
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: activeColor,
              ),
            );
    } else {
      leading = Icon(
        Icons.radio_button_unchecked_rounded,
        key: const ValueKey('pending'),
        size: 20,
        color: CuPalette.tertiaryLabel(context),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Center(
              child: AnimatedSwitcher(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                child: leading,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.8,
                fontWeight: isActive || isDone ? FontWeight.w600 : FontWeight.w500,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
