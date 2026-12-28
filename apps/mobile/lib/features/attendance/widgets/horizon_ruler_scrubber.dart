import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../app/theme.dart';

/// Precision Apple Camera-style horizontal tick-ruler scrubber for choosing
/// the forecast horizon in whole days (`0..30` by default).
class HorizonRulerScrubber extends StatelessWidget {
  const HorizonRulerScrubber({
    super.key,
    required this.value,
    this.minDays = 0,
    this.maxDays = 30,
    required this.onChanged,
  });

  final int value;
  final int minDays;
  final int maxDays;
  final ValueChanged<int> onChanged;

  static const double _trackHeight = 44.0;
  static const double _sidePad = 14.0;
  static const double _pillWidth = 64.0;
  static const double _pillHeight = 22.0;

  void _updateFromLocalX(double localX, double totalWidth) {
    final usable = (totalWidth - _sidePad * 2).clamp(1.0, double.infinity);
    final frac = ((localX - _sidePad) / usable).clamp(0.0, 1.0);
    final next = (minDays + frac * (maxDays - minDays)).round().clamp(minDays, maxDays);
    if (next != value) {
      HapticFeedback.selectionClick();
      onChanged(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final isAmoled =
        isDark && Theme.of(context).colorScheme.surfaceContainerLow == CuPalette.amoledCard;
    final trackBg = isDark
        ? (isAmoled ? const Color(0xFF1C1C1E) : CuPalette.darkSecondaryFill)
        : CuPalette.lightCanvas;
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.07);
    final blue = CuPalette.blue(context);
    final clamped = value.clamp(minDays, maxDays);
    final span = (maxDays - minDays).clamp(1, 100);
    final frac = (clamped - minDays) / span;

    return LayoutBuilder(
      builder: (_, constraints) {
        final w = constraints.maxWidth;
        final usable = (w - _sidePad * 2).clamp(1.0, double.infinity);
        final needleX = _sidePad + usable * frac;
        final pillLeft = (needleX - _pillWidth / 2)
            .clamp(0.0, (w - _pillWidth).clamp(0.0, double.infinity));

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _updateFromLocalX(d.localPosition.dx, w),
          onHorizontalDragStart: (d) => _updateFromLocalX(d.localPosition.dx, w),
          onHorizontalDragUpdate: (d) => _updateFromLocalX(d.localPosition.dx, w),
          child: SizedBox(
            width: w,
            height: _pillHeight + 6.0 + _trackHeight,
            child: Stack(
              children: [
                // Floating blue value pill above the needle
                Positioned(
                  left: pillLeft,
                  top: 0,
                  width: _pillWidth,
                  height: _pillHeight,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: blue,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          clamped == 1 ? '1 day' : '$clamped days',
                          maxLines: 1,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Recessed capsule tick-ruler track
                Positioned(
                  left: 0,
                  right: 0,
                  top: _pillHeight + 6.0,
                  height: _trackHeight,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      decoration: BoxDecoration(
                        color: trackBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderColor, width: 0.6),
                      ),
                      child: CustomPaint(
                        painter: _RulerTickPainter(
                          minDays: minDays,
                          maxDays: maxDays,
                          value: clamped,
                          sidePad: _sidePad,
                          accent: blue,
                          tickColor: isDark
                              ? Colors.white.withValues(alpha: 0.24)
                              : Colors.black.withValues(alpha: 0.20),
                          majorTickColor: isDark
                              ? Colors.white.withValues(alpha: 0.45)
                              : Colors.black.withValues(alpha: 0.38),
                          labelColor: CuPalette.secondaryLabel(context),
                          fillWashAlpha: isDark ? 0.16 : 0.12,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RulerTickPainter extends CustomPainter {
  _RulerTickPainter({
    required this.minDays,
    required this.maxDays,
    required this.value,
    required this.sidePad,
    required this.accent,
    required this.tickColor,
    required this.majorTickColor,
    required this.labelColor,
    required this.fillWashAlpha,
  });

  final int minDays;
  final int maxDays;
  final int value;
  final double sidePad;
  final Color accent;
  final Color tickColor;
  final Color majorTickColor;
  final Color labelColor;
  final double fillWashAlpha;

  @override
  void paint(Canvas canvas, Size size) {
    final span = (maxDays - minDays).clamp(1, 100);
    final usable = (size.width - sidePad * 2).clamp(1.0, double.infinity);
    final needleX = sidePad + usable * ((value - minDays) / span);

    // Subtle blue wash to the left of the needle
    canvas.drawRect(
      Rect.fromLTRB(0, 0, needleX, size.height),
      Paint()..color = accent.withValues(alpha: fillWashAlpha),
    );

    final majors = <int>{
      minDays,
      if (minDays < 7 && maxDays > 7) 7,
      if (minDays < 14 && maxDays > 14) 14,
      if (minDays < 21 && maxDays > 21) 21,
      maxDays,
    };
    for (var day = minDays; day <= maxDays; day++) {
      final x = sidePad + usable * ((day - minDays) / span);
      final isMajor = majors.contains(day);
      final tickH = isMajor ? 14.0 : 8.0;
      const topY = 7.0;
      canvas.drawLine(
        Offset(x, topY),
        Offset(x, topY + tickH),
        Paint()
          ..color = isMajor ? majorTickColor : tickColor
          ..strokeWidth = isMajor ? 1.4 : 1.0
          ..strokeCap = StrokeCap.round,
      );

      if (isMajor) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${day}d',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: labelColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final dx = (x - tp.width / 2).clamp(4.0, size.width - 4.0 - tp.width);
        tp.paint(canvas, Offset(dx, topY + tickH + 4.0));
      }
    }

    // Crisp 2dp vertical System Blue needle
    canvas.drawLine(
      Offset(needleX, 2),
      Offset(needleX, size.height - 2),
      Paint()
        ..color = accent
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RulerTickPainter old) =>
      old.value != value ||
      old.minDays != minDays ||
      old.maxDays != maxDays ||
      old.accent != accent ||
      old.labelColor != labelColor;
}
