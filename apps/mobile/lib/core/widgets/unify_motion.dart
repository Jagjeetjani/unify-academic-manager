import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/theme.dart';

/// Shared helper to honor platform reduced-motion settings consistently.
bool isReducedMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Shared Apple-style critically damped deceleration curve for smooth,
/// zero-bounce 60Hz transitions.
const Curve kUnifyGlideCurve = Cubic(0.22, 1.0, 0.36, 1.0);

/// Reusable tactile press wrapper:
/// - `90ms` ease-out scale down to [scaleDown] (default `0.97`).
/// - `160ms` `Curves.easeOutBack` release bounce.
/// - Optional light selection haptic on tap.
/// - Static when `MediaQuery.disableAnimations` is `true`.
class CuPressable extends StatefulWidget {
  const CuPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scaleDown = 0.97,
    this.enableHaptic = false,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scaleDown;
  final bool enableHaptic;
  final HitTestBehavior behavior;

  @override
  State<CuPressable> createState() => _CuPressableState();
}

class _CuPressableState extends State<CuPressable> {
  bool _pressed = false;

  void _setPressed(bool next) {
    if (_pressed == next) return;
    if (mounted) setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onTap == null && widget.onLongPress == null;
    final reduced = isReducedMotion(context);
    final child = AnimatedScale(
      scale: (_pressed && !disabled && !reduced) ? widget.scaleDown : 1.0,
      duration: Duration(milliseconds: _pressed ? 90 : 160),
      curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    );

    if (disabled) return child;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onLongPress: widget.onLongPress,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.enableHaptic) HapticFeedback.selectionClick();
              widget.onTap?.call();
            },
      child: child,
    );
  }
}

/// Smoothly interpolates numeric readouts (percentages, SGPA/CGPA, counts) with
/// `260ms` `Curves.easeOutCubic`, snapping instantly under reduced motion.
class CuAnimatedNumber extends StatelessWidget {
  const CuAnimatedNumber({
    super.key,
    required this.value,
    required this.builder,
    this.duration = const Duration(milliseconds: 260),
    this.curve = Curves.easeOutCubic,
  });

  final double value;
  final Widget Function(BuildContext context, double value) builder;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    if (isReducedMotion(context)) {
      return builder(context, value);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: duration,
      curve: curve,
      builder: (ctx, animated, _) => builder(ctx, animated),
    );
  }
}

/// Calm concentric-ring live indicator (`LIVE`, `<MEAL> LIVE`, `Live token`).
///
/// Uses a single finite `1400ms` breath triggered periodically by a `Timer`
/// rather than `AnimationController.repeat()` so it stays calm and battery-friendly
/// on devices AND never causes `WidgetTester.pumpAndSettle()` to hang.
/// Renders completely static when `MediaQuery.disableAnimations` is `true`.
class CuPulsingDot extends StatefulWidget {
  const CuPulsingDot({
    super.key,
    required this.color,
    this.size = 6.0,
    this.active = true,
  });

  final Color color;
  final double size;
  final bool active;

  @override
  State<CuPulsingDot> createState() => _CuPulsingDotState();
}

class _CuPulsingDotState extends State<CuPulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  Timer? _pulseTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncPulse();
    });
  }

  @override
  void didUpdateWidget(covariant CuPulsingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
    if (!widget.active || isReducedMotion(context)) {
      _ctrl.value = 0.0;
      return;
    }
    _ctrl.forward(from: 0.0);
    _pulseTimer = Timer.periodic(const Duration(milliseconds: 2200), (_) {
      if (mounted && widget.active && !isReducedMotion(context)) {
        _ctrl.forward(from: 0.0);
      }
    });
  }

  @override
  void dispose() {
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = isReducedMotion(context);
    final ringSize = widget.size * 2.4;

    return SizedBox(
      width: widget.size + 4,
      height: widget.size + 4,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (widget.active && !reduced)
            AnimatedBuilder(
              animation: _ctrl,
              builder: (_, __) {
                final t = Curves.easeOut.transform(_ctrl.value);
                final scale = 0.55 + (t * 0.75);
                final alpha = (1.0 - t) * 0.45;
                if (alpha <= 0.01) return const SizedBox.shrink();
                return OverflowBox(
                  maxWidth: ringSize,
                  maxHeight: ringSize,
                  child: Transform.scale(
                    scale: scale,
                    child: Container(
                      width: ringSize,
                      height: ringSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.color.withValues(alpha: alpha),
                      ),
                    ),
                  ),
                );
              },
            ),
          Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: widget.color,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable animated sliding-thumb segmented control (`240ms`, `easeOutCubic`).
class CuSlidingThumb extends StatelessWidget {
  const CuSlidingThumb({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.height = 36,
    this.padding = 3,
    this.radius = 10,
    this.trackColor,
    this.thumbColor,
    this.activeTextColor,
    this.inactiveTextColor,
    this.fontSize = 12.5,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final double height;
  final double padding;
  final double radius;
  final Color? trackColor;
  final Color? thumbColor;
  final Color? activeTextColor;
  final Color? inactiveTextColor;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final reduced = isReducedMotion(context);
    final count = labels.length.clamp(1, 12);
    final safeIdx = selectedIndex.clamp(0, count - 1);
    final alignX = count == 1 ? 0.0 : -1.0 + (2.0 * safeIdx / (count - 1));
    final track = trackColor ?? CuPalette.secondaryFill(context);
    final thumb = thumbColor ??
        (isDark ? const Color(0xFF3A3A3C) : Colors.white);
    final activeFg = activeTextColor ?? CuPalette.label(context);
    final inactiveFg = inactiveTextColor ?? CuPalette.secondaryLabel(context);

    return Container(
      height: height,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: Alignment(alignX, 0),
            duration: reduced ? Duration.zero : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            child: FractionallySizedBox(
              widthFactor: 1 / count,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: thumb,
                  borderRadius: BorderRadius.circular((radius - padding).clamp(4.0, 20.0)),
                  boxShadow: isDark
                      ? null
                      : const [
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 6,
                            offset: Offset(0, 1.5),
                          ),
                        ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (i != safeIdx) {
                        HapticFeedback.selectionClick();
                        onChanged(i);
                      }
                    },
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: AnimatedDefaultTextStyle(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            style: TextStyle(
                              fontSize: fontSize,
                              fontWeight: i == safeIdx
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: i == safeIdx ? activeFg : inactiveFg,
                            ),
                            child: Text(labels[i], maxLines: 1),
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

/// Fast directional horizontal slide + fade switcher (`200–220ms`, `easeOutCubic`).
/// Slides incoming content from right when [direction] `>= 0` and from left when `< 0`.
class CuDirectionalSwitch extends StatelessWidget {
  const CuDirectionalSwitch({
    super.key,
    required this.child,
    required this.direction,
    this.duration = const Duration(milliseconds: 200),
    this.slideFraction = 0.06,
  });

  final Widget child;
  final int direction;
  final Duration duration;
  final double slideFraction;

  @override
  Widget build(BuildContext context) {
    if (isReducedMotion(context)) return child;
    final incomingX = direction >= 0 ? slideFraction : -slideFraction;
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [
          ...previous,
          if (current != null) current,
        ],
      ),
      transitionBuilder: (w, anim) {
        final isIncoming = w.key == child.key;
        final offset = Tween<Offset>(
          begin: Offset(isIncoming ? incomingX : -incomingX, 0),
          end: Offset.zero,
        ).animate(anim);
        return FadeTransition(
          opacity: anim,
          child: SlideTransition(position: offset, child: w),
        );
      },
      child: child,
    );
  }
}
