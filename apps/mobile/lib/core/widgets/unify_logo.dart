import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Reusable, 60fps animatable **Unify** Converging 'U' (Interlocking Ribbons)
/// brand mark modeled faithfully on the approved Unify squircle logo.
///
/// Motion phases driven by [progress] (`0.0..1.0`):
/// - `0.00–0.45` (Glide): Outer cup walls & inner ribbons draw while gliding
///   gently inward from `±12%` horizontal offset.
/// - `0.45–0.80` (Interlock): Bottom weave completes with `easeInOutCubic` and
///   crossover depth shadow fades in beneath the right overpass ribbon.
/// - `0.80–1.00` (Snap): Subtle scale settle (`0.96 → 1.02 → 1.0`).
class UnifyLogoMark extends StatefulWidget {
  const UnifyLogoMark({
    super.key,
    this.size = 72,
    this.progress = 1.0,
    this.showSquircle = true,
    this.animateOnMount = false,
    this.isBusy = false,
  });

  final double size;
  final double progress;
  final bool showSquircle;
  final bool animateOnMount;
  final bool isBusy;

  @override
  State<UnifyLogoMark> createState() => _UnifyLogoMarkState();
}

class _UnifyLogoMarkState extends State<UnifyLogoMark>
    with TickerProviderStateMixin {
  AnimationController? _mountCtrl;
  AnimationController? _busyCtrl;

  @override
  void initState() {
    super.initState();
    if (widget.animateOnMount) {
      _mountCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      )..forward();
    }
    if (widget.isBusy) {
      _startBusyShimmer();
    }
  }

  void _startBusyShimmer() {
    _busyCtrl ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (!_busyCtrl!.isAnimating) {
      _busyCtrl!.repeat();
    }
  }

  void _stopBusyShimmer() {
    _busyCtrl?.stop();
    _busyCtrl?.value = 0.0;
  }

  @override
  void didUpdateWidget(covariant UnifyLogoMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isBusy != oldWidget.isBusy) {
      if (widget.isBusy) {
        _startBusyShimmer();
      } else {
        _stopBusyShimmer();
      }
    }
  }

  @override
  void dispose() {
    _mountCtrl?.dispose();
    _busyCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final listenable = Listenable.merge([
      if (_mountCtrl != null) _mountCtrl!,
      if (_busyCtrl != null) _busyCtrl!,
    ]);

    Widget buildMark(double p, double shimmer) {
      final clamped = p.clamp(0.0, 1.0);
      // Phase 3 Snap subtle scale settle (0.96 -> 1.02 -> 1.0)
      double scale = 1.0;
      if (!disableAnim && clamped < 1.0) {
        if (clamped < 0.80) {
          scale = 0.96;
        } else {
          final snapT = (clamped - 0.80) / 0.20;
          if (snapT < 0.5) {
            final t = Curves.easeOutCubic.transform(snapT * 2.0);
            scale = 0.96 + (1.02 - 0.96) * t;
          } else {
            final t = Curves.easeInOutCubic.transform((snapT - 0.5) * 2.0);
            scale = 1.02 + (1.0 - 1.02) * t;
          }
        }
      }

      return Transform.scale(
        scale: scale,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: CustomPaint(
            painter: _UnifyLogoPainter(
              progress: clamped,
              showSquircle: widget.showSquircle,
              shimmer: disableAnim ? 0.0 : shimmer,
              isBusy: widget.isBusy && !disableAnim,
            ),
          ),
        ),
      );
    }

    if (disableAnim) {
      return buildMark(1.0, 0.0);
    }

    return AnimatedBuilder(
      animation: listenable,
      builder: (_, __) {
        final effectiveProgress =
            widget.animateOnMount && _mountCtrl != null
                ? _mountCtrl!.value
                : widget.progress;
        final shimmer = _busyCtrl?.value ?? 0.0;
        return buildMark(effectiveProgress, shimmer);
      },
    );
  }
}

class _UnifyLogoPainter extends CustomPainter {
  _UnifyLogoPainter({
    required this.progress,
    required this.showSquircle,
    required this.shimmer,
    required this.isBusy,
  });

  final double progress;
  final bool showSquircle;
  final double shimmer;
  final bool isBusy;

  Path _trimPath(Path source, double t) {
    final clamped = t.clamp(0.0, 1.0);
    if (clamped >= 0.999) return source;
    if (clamped <= 0.001) return Path();
    final out = Path();
    final metrics = source.computeMetrics().toList();
    final total = metrics.fold<double>(0.0, (sum, m) => sum + m.length);
    var remaining = total * clamped;
    for (final metric in metrics) {
      if (remaining <= 0) break;
      final seg = math.min(metric.length, remaining);
      out.addPath(metric.extractPath(0, seg), Offset.zero);
      remaining -= seg;
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final rect = Offset.zero & size;

    if (showSquircle) {
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.225));
      canvas.save();
      canvas.clipRRect(rr);

      // Rich diagonal blue -> indigo -> violet gradient matching the Unify mark
      canvas.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF007BFF),
              Color(0xFF2842D8),
              Color(0xFF4C1D95),
            ],
            stops: [0.0, 0.56, 1.0],
          ).createShader(rect),
      );

      // Subtle inner specular rim
      canvas.drawRRect(
        rr.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = Colors.white.withValues(alpha: 0.14),
      );
    }

    // 3-phase timing curves
    final glideT = Curves.easeOutCubic.transform((progress / 0.45).clamp(0.0, 1.0));
    final offsetMag = (1.0 - glideT) * s * 0.12;
    final drawT = Curves.easeInOutCubic.transform((progress / 0.80).clamp(0.0, 1.0));
    final shadowAlpha = ((progress - 0.45) / 0.35).clamp(0.0, 1.0);

    // Subtle breathing glow modulation when busy during sign-in
    final breath = isBusy ? (0.5 + 0.5 * math.sin(shimmer * math.pi * 2)) : 0.0;
    final strokeW = s * 0.088;
    final outerW = s * 0.080;

    // ------------------------------------------------------------------
    // 1. Outer translucent U-cup walls (left & right fading stems)
    // ------------------------------------------------------------------
    final leftOuter = Path()
      ..moveTo(s * 0.240, s * 0.320)
      ..lineTo(s * 0.240, s * 0.545)
      ..cubicTo(
        s * 0.240,
        s * 0.720,
        s * 0.365,
        s * 0.785,
        s * 0.485,
        s * 0.750,
      );
    final rightOuter = Path()
      ..moveTo(s * 0.760, s * 0.320)
      ..lineTo(s * 0.760, s * 0.545)
      ..cubicTo(
        s * 0.760,
        s * 0.720,
        s * 0.635,
        s * 0.785,
        s * 0.515,
        s * 0.750,
      );

    final leftOuterPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = outerW
      ..strokeCap = StrokeCap.butt
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.04 + breath * 0.06),
          Colors.white.withValues(alpha: 0.72 + breath * 0.14),
          const Color(0xFFBDF1FF).withValues(alpha: 0.90),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, s * 0.30, s, s * 0.50));

    final rightOuterPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = outerW
      ..strokeCap = StrokeCap.butt
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.04 + breath * 0.06),
          const Color(0xFFD5F5FF).withValues(alpha: 0.65 + breath * 0.12),
          const Color(0xFF7DE2FC).withValues(alpha: 0.95),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromLTWH(0, s * 0.30, s, s * 0.50));

    canvas.save();
    canvas.translate(-offsetMag * 0.7, 0);
    canvas.drawPath(_trimPath(leftOuter, drawT), leftOuterPaint);
    canvas.restore();

    canvas.save();
    canvas.translate(offsetMag * 0.7, 0);
    canvas.drawPath(_trimPath(rightOuter, drawT), rightOuterPaint);
    canvas.restore();

    // ------------------------------------------------------------------
    // 2. Left-to-right inner ribbon (underpass with cyan tint at bottom)
    // ------------------------------------------------------------------
    final leftRibbon = Path()
      ..moveTo(s * 0.242, s * 0.245)
      ..cubicTo(
        s * 0.365,
        s * 0.255,
        s * 0.415,
        s * 0.355,
        s * 0.415,
        s * 0.470,
      )
      ..lineTo(s * 0.415, s * 0.545)
      ..cubicTo(
        s * 0.415,
        s * 0.705,
        s * 0.540,
        s * 0.790,
        s * 0.650,
        s * 0.720,
      );

    final drawnLeft = _trimPath(leftRibbon, drawT);
    canvas.save();
    canvas.translate(-offsetMag, 0);
    canvas.drawPath(
      drawnLeft,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomRight,
          colors: [
            Colors.white,
            Color.lerp(Colors.white, const Color(0xFF7DE2FC), 0.70 + breath * 0.15)!,
            const Color(0xFF67D8FA),
          ],
          stops: const [0.0, 0.58, 1.0],
        ).createShader(Rect.fromLTWH(s * 0.18, s * 0.20, s * 0.55, s * 0.62)),
    );
    canvas.restore();

    // ------------------------------------------------------------------
    // 3. Right-to-left inner ribbon (overpass with soft crossover shadow)
    // ------------------------------------------------------------------
    final rightRibbon = Path()
      ..moveTo(s * 0.758, s * 0.245)
      ..cubicTo(
        s * 0.635,
        s * 0.255,
        s * 0.585,
        s * 0.355,
        s * 0.585,
        s * 0.470,
      )
      ..lineTo(s * 0.585, s * 0.545)
      ..cubicTo(
        s * 0.585,
        s * 0.705,
        s * 0.460,
        s * 0.790,
        s * 0.350,
        s * 0.720,
      );

    final drawnRight = _trimPath(rightRibbon, drawT);
    canvas.save();
    canvas.translate(offsetMag, 0);

    // Subtle soft crossover drop shadow so the interlock reads with real depth
    if (shadowAlpha > 0.01) {
      canvas.save();
      canvas.translate(0, s * 0.018);
      canvas.drawPath(
        drawnRight,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW * 1.10
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFF0A1448).withValues(alpha: 0.26 * shadowAlpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.028),
      );
      canvas.restore();
    }

    canvas.drawPath(
      drawnRight,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Colors.white,
            Colors.white,
            Color.lerp(Colors.white, const Color(0xFFE6F6FF), 0.55 - breath * 0.25)!,
          ],
          stops: const [0.0, 0.72, 1.0],
        ).createShader(Rect.fromLTWH(s * 0.26, s * 0.20, s * 0.55, s * 0.62)),
    );
    canvas.restore();

    if (showSquircle) {
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _UnifyLogoPainter old) =>
      old.progress != progress ||
      old.showSquircle != showSquircle ||
      old.shimmer != shimmer ||
      old.isBusy != isBusy;
}
