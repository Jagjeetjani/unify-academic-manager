import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = borderColor ?? theme.colorScheme.outlineVariant;
    final bg = color ?? theme.colorScheme.surfaceContainerLow;
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 20, 4, 10),
  });

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
}

class MetricRing extends StatelessWidget {
  const MetricRing({
    super.key,
    required this.valuePercent,
    required this.color,
    this.size = 76,
    this.strokeWidth = 7.5,
    this.centerLabel,
  });

  final double valuePercent;
  final Color color;
  final double size;
  final double strokeWidth;
  final String? centerLabel;

  @override
  Widget build(BuildContext context) {
    final track = Theme.of(context).colorScheme.outlineVariant;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          progress: (valuePercent / 100.0).clamp(0.0, 1.0),
          color: color,
          trackColor: track,
          strokeWidth: strokeWidth,
        ),
        child: Center(
          child: Text(
            centerLabel ?? '${valuePercent.toStringAsFixed(0)}%',
            style: TextStyle(
              fontSize: size * 0.21,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color color;
  final Color trackColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final activePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class SubjectTypeChip extends StatelessWidget {
  const SubjectTypeChip({super.key, required this.type});
  final String type;

  @override
  Widget build(BuildContext context) {
    final c = CuPalette.sessionTypeColor(type);
    final label = switch (type.toUpperCase()) {
      'P' => 'LAB',
      'T' => 'TUT',
      _ => 'LEC',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: c),
      ),
    );
  }
}

class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 32, color: Theme.of(context).colorScheme.primary),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                textAlign: TextAlign.center,
              ),
              if (action != null) ...[
                const SizedBox(height: 18),
                action!,
              ],
            ],
          ),
        ),
      );
}

/// Interactive Flutter dialog acting as the pluggable [CaptchaSolver].
class DialogCaptchaSolver implements CaptchaSolver {
  DialogCaptchaSolver(
    this.context, {
    this.initialText = '',
    this.ocrHint,
  });

  final BuildContext context;
  final String initialText;
  final String? ocrHint;

  @override
  Future<String?> solve(CaptchaChallenge challenge) async {
    if (!context.mounted) return null;
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CaptchaDialog(
        challenge: challenge,
        initialText: initialText,
        ocrHint: ocrHint,
      ),
    );
  }
}

/// Pure-Dart offline OCR solver with strict 2-attempt silent auto-submit cap
/// and pre-filled manual dialog fallback (respecting remote [ocrEnabled] kill-switch).
class HybridCaptchaSolver implements CaptchaSolver {
  HybridCaptchaSolver(
    this.context, {
    required this.ocrEnabled,
    this.autoSubmitThreshold = CuimsCaptchaOcr.defaultAutoSubmitThreshold,
    this.maxSilentAttempts = 2,
  });

  final BuildContext context;
  final bool ocrEnabled;
  final double autoSubmitThreshold;
  final int maxSilentAttempts;

  @override
  Future<String?> solve(CaptchaChallenge challenge) async {
    var guess = '';
    String? hint;

    if (ocrEnabled) {
      final result = CuimsCaptchaOcr.solve(challenge.imageBytes);
      if (!result.isEmpty) {
        guess = result.text;
        final pct = (result.confidence * 100).round();
        if (result.confidence >= autoSubmitThreshold &&
            result.text.length >= 4 &&
            challenge.attempt <= maxSilentAttempts) {
          return result.text;
        }
        hint = challenge.attempt > maxSilentAttempts
            ? 'Auto-OCR paused — verify code ($pct% match)'
            : 'Pre-filled offline guess ($pct% match) — please verify';
      }
    }

    if (!context.mounted) return null;
    return DialogCaptchaSolver(
      context,
      initialText: guess,
      ocrHint: hint,
    ).solve(challenge);
  }
}

class _CaptchaDialog extends StatefulWidget {
  const _CaptchaDialog({
    required this.challenge,
    this.initialText = '',
    this.ocrHint,
  });
  final CaptchaChallenge challenge;
  final String initialText;
  final String? ocrHint;

  @override
  State<_CaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<_CaptchaDialog> {
  late final _ctrl = TextEditingController(text: widget.initialText);
  late Uint8List _imageBytes = widget.challenge.imageBytes;
  bool _reloading = false;
  String? _reloadError;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final reloadFn = widget.challenge.onReload;
    if (reloadFn == null || _reloading) return;
    setState(() {
      _reloading = true;
      _reloadError = null;
    });
    try {
      final fresh = await reloadFn();
      if (!mounted) return;
      if (fresh != null && fresh.isNotEmpty) {
        final nextGuess = widget.ocrHint != null ? CuimsCaptchaOcr.solve(fresh).text : '';
        setState(() {
          _imageBytes = fresh;
          _ctrl.text = nextGuess;
        });
      } else {
        setState(() => _reloadError = 'Could not reload CAPTCHA.');
      }
    } catch (_) {
      if (mounted) setState(() => _reloadError = 'Could not reload CAPTCHA.');
    } finally {
      if (mounted) setState(() => _reloading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Enter CUIMS CAPTCHA'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.challenge.previousRejected)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Previous code was rejected. Please try again.',
                    style: TextStyle(color: CuPalette.danger, fontSize: 13),
                  ),
                ),
              if (widget.ocrHint != null && !widget.challenge.previousRejected)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    widget.ocrHint!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        _imageBytes,
                        height: 64,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('CAPTCHA image preview unavailable'),
                        ),
                      ),
                    ),
                  ),
                  if (widget.challenge.onReload != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Reload CAPTCHA',
                      onPressed: _reloading ? null : _reload,
                      icon: _reloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ],
              ),
              if (_reloadError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _reloadError!,
                  style: const TextStyle(color: CuPalette.danger, fontSize: 12),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.none,
                decoration: const InputDecoration(
                  labelText: 'Characters shown above',
                  hintText: 'Case-sensitive code',
                ),
                onSubmitted: (v) => Navigator.pop(context, v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _reloading ? null : () => Navigator.pop(context, _ctrl.text),
            child: const Text('Submit'),
          ),
        ],
      );
}
