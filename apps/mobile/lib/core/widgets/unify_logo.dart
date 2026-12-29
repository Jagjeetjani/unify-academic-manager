import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Reusable **Unify** squircle app icon rendered directly from the seamless
/// master `AppIcon` asset (`assets/branding/unify_app_icon.png`).
///
/// Motion operates on the tile as a single seamless unit (zero broken strokes):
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
