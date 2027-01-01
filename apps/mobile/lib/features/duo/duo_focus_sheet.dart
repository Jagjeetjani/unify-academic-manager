import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/services/duo_engine.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

Future<void> showDuoFocusSheet(
  BuildContext context, {
  required String partnerName,
  DateTime? nowOverride,
}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DuoFocusSheet(
        partnerName: partnerName,
        nowOverride: nowOverride,
      ),
    );

/// Minimalist shared Pomodoro focus timer sheet (`useRootNavigator: true`).
/// Writes to Firestore ONLY on Start / Pause / Resume / End — live ticking runs
/// locally via `Timer.periodic(1s)`.
class DuoFocusSheet extends ConsumerStatefulWidget {
  const DuoFocusSheet({
    super.key,
    required this.partnerName,
    this.nowOverride,
  });

  final String partnerName;
  final DateTime? nowOverride;

  @override
  ConsumerState<DuoFocusSheet> createState() => _DuoFocusSheetState();
}

class _DuoFocusSheetState extends ConsumerState<DuoFocusSheet> {
  int _selectedPresetSec = 1500;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final ctrl = ref.read(appControllerProvider.notifier);
    final theme = Theme.of(context);
    final isDark = CuPalette.isDark(context);
    final bg = theme.cardTheme.color ??
        (isDark ? CuPalette.darkCard : CuPalette.lightCard);
    final primary = theme.colorScheme.primary;
    final green = CuPalette.green(context);
    final now = widget.nowOverride ?? DateTime.now();

    final session = state.duoState.focusSession;
    final isRunning = session?.state == DuoFocusState.running &&
        (session?.liveRemainingSec(now) ?? 0) > 0;
    final isPaused = session?.state == DuoFocusState.paused &&
        (session?.remainingSec ?? 0) > 0;
    final isActive = isRunning || isPaused;

    final displaySec = isActive
        ? session!.liveRemainingSec(now)
        : _selectedPresetSec;
    final progress = isActive ? session!.progressAt(now) : 0.0;
    final ringColor = isRunning ? primary : (isPaused ? CuPalette.orange(context) : primary);
    final bottomPad = MediaQuery.viewInsetsOf(context).bottom > 0
        ? MediaQuery.viewInsetsOf(context).bottom + 12.0
        : MediaQuery.viewPaddingOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: theme.dividerColor, width: 0.6)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + bottomPad),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: CuPalette.tertiaryLabel(context),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Study Timer',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: CuPalette.label(context),
                    ),
                  ),
                ),
                StatusPill(
                  label: 'Synced with ${widget.partnerName}',
                  color: isRunning ? green : CuPalette.secondaryLabel(context),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Center(
              child: SizedBox(
                width: 176,
                height: 176,
                child: CustomPaint(
                  painter: _FocusRingPainter(
                    progress: progress,
                    trackColor: CuPalette.secondaryFill(context),
                    activeColor: ringColor,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          DuoFocusSession.formatCountdown(displaySec),
                          style: TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                            color: CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isRunning
                              ? 'Focusing'
                              : (isPaused ? 'Paused' : DuoFocusSession.labelForDuration(_selectedPresetSec)),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (!isActive) ...[
              CuSegmentedControl<int>(
                segments: const [
                  (1500, '25m Focus'),
                  (3000, '50m Deep Work'),
                ],
                selected: _selectedPresetSec,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedPresetSec = v);
                },
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey('duo-focus-start-btn'),
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  ctrl.startDuoFocus(_selectedPresetSec);
                },
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Start Together'),
              ),
            ] else ...[
              FilledButton(
                key: const ValueKey('duo-focus-toggle-btn'),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  if (isRunning) {
                    ctrl.pauseDuoFocus();
                  } else {
                    ctrl.resumeDuoFocus();
                  }
                },
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(isRunning ? 'Pause' : 'Resume'),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('duo-focus-end-btn'),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  ctrl.endDuoFocus();
                },
                child: Text(
                  'End Session',
                  style: TextStyle(
                    color: CuPalette.red(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FocusRingPainter extends CustomPainter {
  _FocusRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 14) / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9.0
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0.001) {
      final activePaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9.0
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FocusRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}
