import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../app/theme.dart';
import '../../core/widgets/unify_motion.dart';

/// Softly blurred synthetic QR matrix placeholder with a calm diagonal shimmer
/// sweep and centered status pill (`Fetching live pass…` / `Slow connection ·
/// still trying…` / `Pass not loaded` + `Tap to Retry`).
///
/// - Never encodes a fake or UID-only scannable QR code.
/// - Respects `MediaQuery.disableAnimations` (static shimmer, zero repeating
///   ticker, zero pending slow-connection timer).
class BlurredShimmerQrPlaceholder extends StatefulWidget {
  const BlurredShimmerQrPlaceholder({
    super.key,
    required this.size,
    required this.isLoading,
    required this.onRetry,
    this.errorText,
  });

  final double size;
  final bool isLoading;
  final VoidCallback onRetry;
  final String? errorText;

  @override
  State<BlurredShimmerQrPlaceholder> createState() =>
      _BlurredShimmerQrPlaceholderState();
}

class _BlurredShimmerQrPlaceholderState
    extends State<BlurredShimmerQrPlaceholder>
    with SingleTickerProviderStateMixin {
  AnimationController? _shimmerCtrl;
  bool _shimmerRunning = false;
  Timer? _slowTimer;
  bool _isSlow = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant BlurredShimmerQrPlaceholder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLoading != widget.isLoading) {
      _syncAnimations();
    }
  }

  void _syncAnimations() {
    final reduced = isReducedMotion(context);
    if (widget.isLoading && !reduced) {
      if (!_shimmerRunning) {
        _shimmerCtrl ??= AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 1400),
        );
        _shimmerCtrl!.repeat();
        _shimmerRunning = true;
      }
      if (_slowTimer == null && !_isSlow) {
        _slowTimer = Timer(const Duration(seconds: 4), () {
          if (mounted && widget.isLoading) {
            setState(() => _isSlow = true);
          }
        });
      }
    } else {
      _shimmerCtrl?.stop();
      _shimmerCtrl?.value = 0.45;
      _shimmerRunning = false;
      _slowTimer?.cancel();
      _slowTimer = null;
      if (!widget.isLoading && _isSlow) {
        _isSlow = false;
      }
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    _slowTimer = null;
    _shimmerCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = isReducedMotion(context);
    final shimmerAnim =
        _shimmerCtrl ?? const AlwaysStoppedAnimation<double>(0.45);
    final radius = BorderRadius.circular(16);

    return SizedBox(
      key: const ValueKey('blurred-shimmer-qr'),
      width: widget.size,
      height: widget.size,
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Softly blurred synthetic QR matrix silhouette (never scannable).
            const ColoredBox(color: Color(0xFFF6F6F9)),
            RepaintBoundary(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 5.5, sigmaY: 5.5),
                child: const Opacity(
                  opacity: 0.24,
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: CustomPaint(
                      painter: _SyntheticQrSilhouettePainter(),
                    ),
                  ),
                ),
              ),
            ),

            // Smooth diagonal shimmer sweep (static under disableAnimations).
            if (widget.isLoading)
              IgnorePointer(
                child: AnimatedBuilder(
                  animation: shimmerAnim,
                  builder: (_, __) {
                    final shift = reduced ? 0.0 : (shimmerAnim.value * 2.4 - 1.2);
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(shift - 0.7, -1.0),
                          end: Alignment(shift + 0.7, 1.0),
                          colors: const [
                            Color(0x00FFFFFF),
                            Color(0x88FFFFFF),
                            Color(0x00FFFFFF),
                          ],
                          stops: const [0.25, 0.50, 0.75],
                        ),
                      ),
                    );
                  },
                ),
              ),

            // Centered frosted status pill overlay
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.90),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.black.withValues(alpha: 0.08),
                      width: 0.8,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x12000000),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: widget.isLoading
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: CuPalette.info,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                _isSlow
                                    ? 'Slow connection · still trying…'
                                    : 'Fetching live pass…',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12.2,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.wifi_off_rounded,
                                  size: 15,
                                  color: CuPalette.warning,
                                ),
                                SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'Pass not loaded',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.black87,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (widget.errorText != null &&
                                widget.errorText!.trim().isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                widget.errorText!.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                backgroundColor:
                                    CuPalette.info.withValues(alpha: 0.14),
                                foregroundColor: CuPalette.info,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                widget.onRetry();
                              },
                              icon: const Icon(Icons.refresh_rounded, size: 14),
                              label: const Text(
                                'Tap to Retry',
                                style: TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Decorative synthetic QR-like block pattern (non-decodable, blurred heavily).
class _SyntheticQrSilhouettePainter extends CustomPainter {
  const _SyntheticQrSilhouettePainter();

  @override
  void paint(Canvas canvas, Size size) {
    const n = 21;
    final cell = size.shortestSide / n;
    final paint = Paint()..color = Colors.black;

    void drawFinder(int gx, int gy) {
      final outer = Rect.fromLTWH(gx * cell, gy * cell, 7 * cell, 7 * cell);
      canvas.drawRect(outer, paint);
      final mid = Rect.fromLTWH(
        (gx + 1) * cell,
        (gy + 1) * cell,
        5 * cell,
        5 * cell,
      );
      canvas.drawRect(mid, Paint()..color = Colors.white);
      final inner = Rect.fromLTWH(
        (gx + 2) * cell,
        (gy + 2) * cell,
        3 * cell,
        3 * cell,
      );
      canvas.drawRect(inner, paint);
    }

    drawFinder(0, 0);
    drawFinder(n - 7, 0);
    drawFinder(0, n - 7);

    // Deterministic decorative dots outside finder quiet zones.
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final inTopLeft = r < 8 && c < 8;
        final inTopRight = r < 8 && c >= n - 8;
        final inBottomLeft = r >= n - 8 && c < 8;
        if (inTopLeft || inTopRight || inBottomLeft) continue;
        final hash = (r * 73 + c * 41 + r * c * 13) % 7;
        if (hash == 0 || hash == 2 || hash == 5) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell * 0.92, cell * 0.92),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SyntheticQrSilhouettePainter oldDelegate) =>
      false;
}
