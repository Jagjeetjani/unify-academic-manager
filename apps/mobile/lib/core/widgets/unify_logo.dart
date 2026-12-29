import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Reusable **Unify** squircle app icon rendered directly from the seamless
/// master `AppIcon` asset (`assets/branding/unify_app_icon.png`).
///
/// Used on `LoginPage` and `FirstLoginSyncView` (no vector ribbons here).
/// Motion operates on the tile as a single seamless unit:
/// - [progress] (`0.0..1.0`): smooth opacity fade + gentle scale settle
///   (`0.88 → 1.015 → 1.0`).
/// - [isBusy]: subtle breathing scale pulse (`1.0 → 1.045 → 1.0`), automatically
///   disabled whenever `MediaQuery.maybeDisableAnimationsOf(context)` is true.
class UnifyLogoMark extends StatefulWidget {
  const UnifyLogoMark({
    super.key,
    this.size = 72,
    this.progress = 1.0,
    this.showSquircle = true,
    this.animateOnMount = false,
    this.isBusy = false,
  });

  /// Single in-app source of truth downsampled from the seamless iOS AppIcon.
  static const String assetPath = 'assets/branding/unify_app_icon.png';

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
  bool _disableAnim = false;
  bool _precached = false;

  @override
  void initState() {
    super.initState();
    if (widget.animateOnMount) {
      _mountCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 620),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      precacheImage(const AssetImage(UnifyLogoMark.assetPath), context);
    }
    final nextDisable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final wasDisabled = _disableAnim;
    _disableAnim = nextDisable;

    if (nextDisable) {
      _mountCtrl?.value = 1.0;
      _stopBusyPulse();
    } else {
      if (widget.animateOnMount &&
          _mountCtrl != null &&
          !_mountCtrl!.isCompleted &&
          !_mountCtrl!.isAnimating) {
        _mountCtrl!.forward();
      }
      if (widget.isBusy && (wasDisabled || !(_busyCtrl?.isAnimating ?? false))) {
        _startBusyPulse();
      }
    }
  }

  void _startBusyPulse() {
    if (_disableAnim) return;
    _busyCtrl ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    if (!_busyCtrl!.isAnimating) {
      _busyCtrl!.repeat();
    }
  }

  void _stopBusyPulse() {
    _busyCtrl?.stop();
    _busyCtrl?.value = 0.0;
  }

  @override
  void didUpdateWidget(covariant UnifyLogoMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isBusy != oldWidget.isBusy) {
      if (widget.isBusy && !_disableAnim) {
        _startBusyPulse();
      } else {
        _stopBusyPulse();
      }
    }
  }

  @override
  void dispose() {
    _mountCtrl?.dispose();
    _busyCtrl?.dispose();
    super.dispose();
  }

  Widget _buildIconTile() {
    final img = Image.asset(
      UnifyLogoMark.assetPath,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      isAntiAlias: true,
    );

    if (!widget.showSquircle) {
      return SizedBox(width: widget.size, height: widget.size, child: img);
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.size * 0.225),
        child: img,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final tile = _buildIconTile();

    if (disableAnim) {
      return tile;
    }

    final listenable = Listenable.merge([
      if (_mountCtrl != null) _mountCtrl!,
      if (_busyCtrl != null) _busyCtrl!,
    ]);

    return AnimatedBuilder(
      animation: listenable,
      child: tile,
      builder: (_, child) {
        final effectiveProgress = widget.animateOnMount && _mountCtrl != null
            ? _mountCtrl!.value
            : widget.progress;
        final clamped = effectiveProgress.clamp(0.0, 1.0);

        // Single-unit entrance: crisp fade (0..0.42) + gentle scale settle (0.88 -> 1.015 -> 1.0)
        final opacity = Curves.easeOutCubic.transform(
          (clamped / 0.42).clamp(0.0, 1.0),
        );
        double scale = 1.0;
        if (clamped < 1.0) {
          if (clamped < 0.72) {
            final t = Curves.easeOutCubic.transform(clamped / 0.72);
            scale = 0.88 + (1.015 - 0.88) * t;
          } else {
            final t = Curves.easeInOutCubic.transform((clamped - 0.72) / 0.28);
            scale = 1.015 + (1.0 - 1.015) * t;
          }
        }

        // Subtle breathing pulse while authenticating/syncing
        if (widget.isBusy && _busyCtrl != null) {
          final breath = 0.5 - 0.5 * math.cos(_busyCtrl!.value * math.pi * 2);
          scale *= 1.0 + 0.045 * breath;
        }

        return Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: child,
          ),
        );
      },
    );
  }
}

/// Cold-boot-only woven cyan-and-white ribbon mark that draws in over
/// [ribbonProgress] (`0.0..1.0`) and cross-dissolves cleanly into the seamless
/// `unify_app_icon.png` asset over [crossFadeProgress] (`0.0..1.0`).
///
/// Strictly reserved for `UnifyBootScreen`. Respects `disableAnimations` by
/// skipping directly to the static seamless PNG.
class UnifyColdBootLogoMark extends StatelessWidget {
  const UnifyColdBootLogoMark({
    super.key,
    this.size = 88,
    required this.ribbonProgress,
    required this.crossFadeProgress,
  });

  final double size;
  /// `0.0..1.0` driving the ribbon weave-in phase (~450–550ms).
  final double ribbonProgress;
  /// `0.0..1.0` cross-dissolving the ribbons into the seamless PNG (~120–150ms).
  final double crossFadeProgress;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.225);
    final pngTile = ClipRRect(
      borderRadius: radius,
      child: Image.asset(
        UnifyLogoMark.assetPath,
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        isAntiAlias: true,
      ),
    );

    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnim || crossFadeProgress >= 0.999) {
      return SizedBox(width: size, height: size, child: pngTile);
    }

    final fade = Curves.easeInOutCubic.transform(crossFadeProgress.clamp(0.0, 1.0));
    final settle = 0.97 + 0.03 * Curves.easeOutCubic.transform(
      ((ribbonProgress * 0.85) + (crossFadeProgress * 0.15)).clamp(0.0, 1.0),
    );

    return Transform.scale(
      scale: settle,
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Animated cyan/white woven ribbon layer fading out cleanly
              if (fade < 0.999)
                Opacity(
                  key: const ValueKey('boot-ribbon-layer'),
                  opacity: 1.0 - fade,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _ColdBootRibbonPainter(
                        progress: ribbonProgress.clamp(0.0, 1.0),
                      ),
                    ),
                  ),
                ),
              // Seamless master PNG dissolving smoothly in over the ribbons
              if (fade > 0.001)
                Opacity(
                  key: const ValueKey('boot-png-layer'),
                  opacity: fade,
                  child: pngTile,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColdBootRibbonPainter extends CustomPainter {
  const _ColdBootRibbonPainter({required this.progress});
  final double progress;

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

    // Exact 3-stop diagonal gradient matching Icon-App-1024x1024@1x.png
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF007AFF),
            Color(0xFF2241DA),
            Color(0xFF4C1D95),
          ],
          stops: [0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    final glideT = Curves.easeOutCubic.transform((progress / 0.55).clamp(0.0, 1.0));
    final offsetMag = (1.0 - glideT) * s * 0.09;
    final drawT = Curves.easeInOutCubic.transform((progress / 0.90).clamp(0.0, 1.0));
    final legAlpha = Curves.easeOutCubic.transform(((progress - 0.12) / 0.65).clamp(0.0, 1.0));
    final shadowAlpha = ((progress - 0.50) / 0.40).clamp(0.0, 1.0);
    final strokeW = s * 0.088;
    final outerW = s * 0.078;

    // 1. Seamless fading outer U-cup walls (butt caps hidden smoothly under inner weave)
    if (legAlpha > 0.01) {
      final leftOuter = Path()
        ..moveTo(s * 0.236, s * 0.315)
        ..lineTo(s * 0.236, s * 0.545)
        ..cubicTo(
          s * 0.236,
          s * 0.705,
          s * 0.355,
          s * 0.768,
          s * 0.468,
          s * 0.742,
        );
      final rightOuter = Path()
        ..moveTo(s * 0.764, s * 0.315)
        ..lineTo(s * 0.764, s * 0.545)
        ..cubicTo(
          s * 0.764,
          s * 0.705,
          s * 0.645,
          s * 0.768,
          s * 0.532,
          s * 0.742,
        );

      final outerRect = Rect.fromLTWH(0, s * 0.30, s, s * 0.48);
      canvas.save();
      canvas.translate(-offsetMag * 0.55, 0);
      canvas.drawPath(
        _trimPath(leftOuter, drawT),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = outerW
          ..strokeCap = StrokeCap.butt
          ..strokeJoin = StrokeJoin.round
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white.withValues(alpha: 0.68 * legAlpha),
              const Color(0xFFBDF1FF).withValues(alpha: 0.90 * legAlpha),
            ],
            stops: const [0.0, 0.58, 1.0],
          ).createShader(outerRect),
      );
      canvas.restore();

      canvas.save();
      canvas.translate(offsetMag * 0.55, 0);
      canvas.drawPath(
        _trimPath(rightOuter, drawT),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = outerW
          ..strokeCap = StrokeCap.butt
          ..strokeJoin = StrokeJoin.round
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.0),
              const Color(0xFFD5F5FF).withValues(alpha: 0.64 * legAlpha),
              const Color(0xFF7DE2FC).withValues(alpha: 0.92 * legAlpha),
            ],
            stops: const [0.0, 0.58, 1.0],
          ).createShader(outerRect),
      );
      canvas.restore();
    }

    // 2. Left-to-right inner cyan-white underpass ribbon (single smooth bezier)
    final leftRibbon = Path()
      ..moveTo(s * 0.236, s * 0.244)
      ..cubicTo(
        s * 0.362,
        s * 0.252,
        s * 0.415,
        s * 0.352,
        s * 0.415,
        s * 0.470,
      )
      ..lineTo(s * 0.415, s * 0.545)
      ..cubicTo(
        s * 0.415,
        s * 0.695,
        s * 0.525,
        s * 0.772,
        s * 0.635,
        s * 0.722,
      );

    canvas.save();
    canvas.translate(-offsetMag, 0);
    canvas.drawPath(
      _trimPath(leftRibbon, drawT),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomRight,
          colors: [
            Colors.white,
            Color(0xFF9BE8FD),
            Color(0xFF67D8FA),
          ],
          stops: [0.0, 0.58, 1.0],
        ).createShader(Rect.fromLTWH(s * 0.18, s * 0.20, s * 0.55, s * 0.60)),
    );
    canvas.restore();

    // 3. Right-to-left white overpass ribbon with crossover shadow clipped softly to center
    final rightRibbon = Path()
      ..moveTo(s * 0.764, s * 0.244)
      ..cubicTo(
        s * 0.638,
        s * 0.252,
        s * 0.585,
        s * 0.352,
        s * 0.585,
        s * 0.470,
      )
      ..lineTo(s * 0.585, s * 0.545)
      ..cubicTo(
        s * 0.585,
        s * 0.695,
        s * 0.475,
        s * 0.772,
        s * 0.365,
        s * 0.722,
      );
    final drawnRight = _trimPath(rightRibbon, drawT);

    canvas.save();
    canvas.translate(offsetMag, 0);
    if (shadowAlpha > 0.01) {
      canvas.save();
      // Confine shadow strictly to the central crossover weave to avoid end-cap blobs
      canvas.clipRect(Rect.fromLTWH(s * 0.38, s * 0.52, s * 0.24, s * 0.28));
      canvas.translate(0, s * 0.016);
      canvas.drawPath(
        drawnRight,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW * 1.06
          ..strokeCap = StrokeCap.butt
          ..color = const Color(0xFF0A1448).withValues(alpha: 0.24 * shadowAlpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.026),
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
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            Colors.white,
            Colors.white,
            Color(0xFFE6F6FF),
          ],
          stops: [0.0, 0.72, 1.0],
        ).createShader(Rect.fromLTWH(s * 0.26, s * 0.20, s * 0.55, s * 0.60)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ColdBootRibbonPainter old) =>
      old.progress != progress;
}
