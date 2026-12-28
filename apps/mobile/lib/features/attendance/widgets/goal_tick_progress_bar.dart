import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/unify_motion.dart';

/// Lightweight slim horizontal progress bar (`5dp` default) with a crisp
/// vertical target notch tick (`11dp` tall) positioned accurately at [goalPercent].
class CuGoalTickProgressBar extends StatelessWidget {
  const CuGoalTickProgressBar({
    super.key,
    required this.progress,
    required this.goalPercent,
    required this.color,
    this.height = 5.0,
    this.comparisonProgress,
    this.comparisonColor,
    this.revealFactor = 1.0,
  });

  final double progress;
  final double goalPercent;
  final Color color;
  final double height;
  final double? comparisonProgress;
  final Color? comparisonColor;
  final double revealFactor;

  /// Pure math helper for computing notch tick left offset inside [maxWidth].
  static double computeTickLeft({
    required double maxWidth,
    required double goalPercent,
    double tickWidth = 2.0,
  }) {
    final frac = (goalPercent / 100.0).clamp(0.0, 1.0);
    return (maxWidth * frac - tickWidth / 2)
        .clamp(0.0, math.max(0.0, maxWidth - tickWidth));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final track = CuPalette.secondaryFill(context);
    final reduced = isReducedMotion(context);
    final effectiveReveal = reduced ? 1.0 : revealFactor.clamp(0.0, 1.0);
    final clamped = (progress.clamp(0.0, 1.0)) * effectiveReveal;
    final tickColor = isDark
        ? Colors.white.withValues(alpha: 0.78)
        : Colors.black.withValues(alpha: 0.55);

    return LayoutBuilder(
      builder: (_, constraints) {
        final maxW = constraints.maxWidth;
        final totalH = math.max(11.0, height + 4.0);
        final tickLeft = computeTickLeft(
          maxWidth: maxW,
          goalPercent: goalPercent,
        );
        return SizedBox(
          height: totalH,
          width: double.infinity,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: height,
                width: maxW,
                decoration: BoxDecoration(
                  color: track,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              if (comparisonProgress != null)
                AnimatedContainer(
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  height: height,
                  width: maxW * (comparisonProgress!.clamp(0.0, 1.0) * effectiveReveal),
                  decoration: BoxDecoration(
                    color: (comparisonColor ?? color).withValues(alpha: 0.36),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              AnimatedContainer(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                height: height,
                width: maxW * clamped,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Positioned(
                left: tickLeft,
                top: 0,
                bottom: 0,
                child: Container(
                  width: 1.8,
                  decoration: BoxDecoration(
                    color: tickColor,
                    borderRadius: BorderRadius.circular(1.0),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
