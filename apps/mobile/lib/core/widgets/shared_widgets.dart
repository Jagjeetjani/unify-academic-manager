import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../features/attendance/attendance_helpers.dart';
import 'unify_motion.dart';

export '../../features/attendance/attendance_helpers.dart'
    show
        effectiveGoalForSubject,
        effectiveGoalPercentForSubject,
        normalizeSubjectGoalKey;
export '../../features/attendance/widgets/goal_tick_progress_bar.dart';

bool hasCustomSubjectGoal(AppPreferences prefs, String subjectCode) =>
    hasCustomGoal(prefs, subjectCode);

/// Shared single-source-of-truth overall attendance metrics used by both
/// Summary (`DashboardPage`) and `AttendancePage`.
class AttendanceSummaryStats {
  const AttendanceSummaryStats({
    required this.visible,
    required this.totalDelivered,
    required this.totalEffectiveAttended,
    required this.overallPercentage,
    required this.shortSubjects,
  });

  final List<SubjectAttendance> visible;
  final int totalDelivered;
  final int totalEffectiveAttended;
  /// `null` when zero classes have been delivered (pre-semester `0/0`).
  final double? overallPercentage;
  final List<SubjectAttendance> shortSubjects;

  bool get hasClasses => totalDelivered > 0;
  bool get isOnTrack => hasClasses && shortSubjects.isEmpty;
}

AttendanceSummaryStats computeOverallAttendance({
  required List<SubjectAttendance> subjects,
  required Set<String> hiddenCodes,
  required double targetPercent,
  Map<String, int> subjectGoals = const {},
}) {
  final visible =
      subjects.where((a) => !hiddenCodes.contains(a.subjectCode)).toList();
  final totalDel = visible.fold(0, (s, a) => s + a.delivered);
  final totalEff = visible.fold(0, (s, a) => s + a.effectiveAttended);
  final short = visible.where((a) {
    final override = subjectGoals[normalizeSubjectGoalKey(a.subjectCode)];
    final goal =
        override != null ? override.clamp(60, 95).toDouble() : targetPercent;
    return a.delivered > 0 && a.percentage < goal;
  }).toList();
  return AttendanceSummaryStats(
    visible: visible,
    totalDelivered: totalDel,
    totalEffectiveAttended: totalEff,
    overallPercentage: totalDel > 0 ? (totalEff / totalDel) * 100.0 : null,
    shortSubjects: short,
  );
}

// -----------------------------------------------------------------------------
// Apple iOS 26 HIG Primitives
// -----------------------------------------------------------------------------

/// Solid grouped Apple HIG container (`16dp` radius, zero heavy shadow).
class CuGroupedCard extends StatelessWidget {
  const CuGroupedCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.onLongPress,
    this.color,
    this.borderColor,
    this.radius = 16,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final bg = color ?? CuPalette.cardBg(context);
    final border = borderColor ??
        (isDark ? CuPalette.cardBorder(context) : Colors.transparent);
    final br = BorderRadius.circular(radius);
    final shape = RoundedRectangleBorder(
      borderRadius: br,
      side: border == Colors.transparent
          ? BorderSide.none
          : BorderSide(color: border, width: 0.6),
    );

    final content = padding == EdgeInsets.zero
        ? child
        : Padding(padding: padding, child: child);

    return Material(
      color: bg,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: (onTap == null && onLongPress == null)
          ? content
          : InkWell(
              customBorder: shape,
              onTap: onTap,
              onLongPress: onLongPress,
              child: content,
            ),
    );
  }
}

/// Renders rows inside a single [CuGroupedCard] separated by Apple inset hairlines.
class CuInsetGroupedList extends StatelessWidget {
  const CuInsetGroupedList({
    super.key,
    required this.children,
    this.dividerIndent = 16,
    this.dividerEndIndent = 0,
  });

  final List<Widget> children;
  final double dividerIndent;
  final double dividerEndIndent;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final sepColor = CuPalette.separator(context);
    return CuGroupedCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              children[i],
              if (i < children.length - 1)
                Divider(
                  height: 0.6,
                  thickness: 0.6,
                  indent: dividerIndent,
                  endIndent: dividerEndIndent,
                  color: sepColor,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact uppercase Apple section label (`11.5–12sp`, semibold, muted gray).
class CuSectionHeader extends StatelessWidget {
  const CuSectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 20, 16, 8),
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
                title.toUpperCase(),
                style: CuType.kicker.copyWith(
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      );
}

/// Rounded-square (`8dp` radius) filled system-color icon badge (Apple Settings/Health).
class CuAppIconBadge extends StatelessWidget {
  const CuAppIconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 30,
    this.iconSize = 17,
  });

  final IconData icon;
  final Color color;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size * 0.27),
        ),
        child: Icon(icon, size: iconSize, color: Colors.white),
      );
}

/// Slim rounded horizontal progress indicator (`5–6dp` height) with subtle track.
class CuSlimProgressBar extends StatelessWidget {
  const CuSlimProgressBar({
    super.key,
    required this.progress,
    required this.color,
    this.height = 5.5,
  });

  final double progress;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final track = CuPalette.secondaryFill(context);
    final clamped = progress.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: height,
        width: double.infinity,
        color: track,
        child: AnimatedFractionallySizedBox(
          duration: isReducedMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: Alignment.centerLeft,
          widthFactor: clamped,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }
}

/// Authentic slim Apple pill segmented switcher with animated sliding thumb.
class CuSegmentedControl<T> extends StatelessWidget {
  const CuSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<(T value, String label)> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final trackColor = CuPalette.secondaryFill(context);
    final thumbColor =
        isDark ? CuPalette.darkActiveThumb : CuPalette.lightCard;
    final idx = segments.indexWhere((s) => s.$1 == selected).clamp(0, segments.length - 1);

    return Container(
      height: 36,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final segW = constraints.maxWidth / segments.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: isReducedMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                left: segW * idx,
                top: 0,
                bottom: 0,
                width: segW,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: thumbColor,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: isDark
                        ? null
                        : const [
                            BoxShadow(
                              color: Color(0x18000000),
                              blurRadius: 4,
                              offset: Offset(0, 1.5),
                            ),
                          ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (value, label) in segments)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (value != selected) {
                            HapticFeedback.selectionClick();
                            onChanged(value);
                          }
                        },
                        child: Center(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: value == selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: CuPalette.label(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Existing Shared Components (Calibrated to Apple HIG)
// -----------------------------------------------------------------------------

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
  Widget build(BuildContext context) => CuGroupedCard(
        padding: padding,
        onTap: onTap,
        color: color,
        borderColor: borderColor,
        child: child,
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 20, 4, 8),
  });

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => CuSectionHeader(
        title: title,
        trailing: trailing,
        padding: padding,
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
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: CuPalette.isDark(context) ? 0.2 : 0.13),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12.5, color: color),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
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
    final track = CuPalette.secondaryFill(context);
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
              fontWeight: FontWeight.w700,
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
    final c = CuPalette.sessionTypeColor(type, dark: CuPalette.isDark(context));
    final label = switch (type.toUpperCase()) {
      'P' => 'LAB',
      'T' => 'TUT',
      _ => 'LEC',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: CuPalette.isDark(context) ? 0.2 : 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c),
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
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: CuPalette.blue(context).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 30, color: CuPalette.blue(context)),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                  textAlign: TextAlign.center,
                ),
              ],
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
        final nextGuess =
            widget.ocrHint != null ? CuimsCaptchaOcr.solve(fresh).text : '';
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
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Previous code was rejected. Please try again.',
                    style: TextStyle(color: CuPalette.red(context), fontSize: 13),
                  ),
                ),
              if (widget.ocrHint != null && !widget.challenge.previousRejected)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    widget.ocrHint!,
                    style: TextStyle(
                      fontSize: 12,
                      color: CuPalette.secondaryLabel(context),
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
                  style: TextStyle(color: CuPalette.red(context), fontSize: 12),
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
            onPressed:
                _reloading ? null : () => Navigator.pop(context, _ctrl.text),
            child: const Text('Submit'),
          ),
        ],
      );
}

/// Reusable animated refresh action for headers and inline empty states.
/// - On tap: fires `HapticFeedback.lightImpact()`.
/// - While [isLoading] is true: continuously spins (`900ms` per turn), or renders
///   static muted icon when `MediaQuery.maybeDisableAnimationsOf(context)` is true.
/// - On fresh completion ([completedSeq] increment or `isLoading: true -> false`):
///   briefly morphs into a crisp Apple System Green checkmark for `700ms`.
class CuAnimatedRefreshButton extends StatefulWidget {
  const CuAnimatedRefreshButton({
    super.key,
    required this.isLoading,
    required this.onPressed,
    this.completedSeq = 0,
    this.tooltip = 'Refresh',
    this.label,
    this.color,
    this.size = 20,
    this.showStatusDot = false,
  });

  final bool isLoading;
  final VoidCallback? onPressed;
  final int completedSeq;
  final String tooltip;
  final String? label;
  final Color? color;
  final double size;
  final bool showStatusDot;

  @override
  State<CuAnimatedRefreshButton> createState() =>
      _CuAnimatedRefreshButtonState();
}

class _CuAnimatedRefreshButtonState extends State<CuAnimatedRefreshButton>
    with SingleTickerProviderStateMixin {
  AnimationController? _spinCtrl;
  Timer? _checkTimer;
  bool _showCheck = false;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncSpinState();
  }

  @override
  void didUpdateWidget(covariant CuAnimatedRefreshButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final completedFresh = widget.completedSeq > oldWidget.completedSeq ||
        (oldWidget.isLoading && !widget.isLoading && widget.completedSeq == oldWidget.completedSeq);
    if (widget.isLoading && _showCheck) {
      _checkTimer?.cancel();
      _showCheck = false;
    } else if (!widget.isLoading && completedFresh) {
      _triggerCheckFlash();
    }
    _syncSpinState();
  }

  void _syncSpinState() {
    if (widget.isLoading && !_reduced) {
      _spinCtrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      );
      if (!_spinCtrl!.isAnimating) {
        _spinCtrl!.repeat();
      }
    } else {
      _spinCtrl?.stop();
      _spinCtrl?.value = 0.0;
    }
  }

  void _triggerCheckFlash() {
    if (_reduced) return;
    _checkTimer?.cancel();
    setState(() => _showCheck = true);
    _checkTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _showCheck = false);
    });
  }

  @override
  void dispose() {
    _checkTimer?.cancel();
    _checkTimer = null;
    _spinCtrl?.dispose();
    super.dispose();
  }

  void _handleTap() {
    HapticFeedback.lightImpact();
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.color ?? CuPalette.blue(context);
    final green = CuPalette.green(context);

    Widget iconGraphic;
    if (_showCheck && !widget.isLoading) {
      iconGraphic = Icon(
        Icons.check_rounded,
        key: const ValueKey('refresh-check'),
        size: widget.size,
        color: green,
      );
    } else {
      final rawIcon = Icon(
        Icons.refresh_rounded,
        size: widget.size,
        color: widget.isLoading && _reduced
            ? CuPalette.secondaryLabel(context)
            : tint,
      );
      iconGraphic = (widget.isLoading && !_reduced && _spinCtrl != null)
          ? RotationTransition(
              key: const ValueKey('refresh-spin'),
              turns: _spinCtrl!,
              child: rawIcon,
            )
          : KeyedSubtree(
              key: const ValueKey('refresh-idle'),
              child: rawIcon,
            );
    }

    final animatedIcon = AnimatedSwitcher(
      duration: _reduced ? Duration.zero : const Duration(milliseconds: 200),
      child: iconGraphic,
    );

    if (widget.label != null) {
      return OutlinedButton.icon(
        onPressed: widget.isLoading ? null : _handleTap,
        icon: animatedIcon,
        label: Text(widget.label!),
      );
    }

    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: widget.tooltip,
      onPressed: widget.onPressed == null ? null : _handleTap,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          animatedIcon,
          if (widget.showStatusDot && !widget.isLoading && !_showCheck)
            Positioned(
              right: -1,
              top: -1,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: green,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    width: 1.2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
