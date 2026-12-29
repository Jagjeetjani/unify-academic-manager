import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/widgets/unify_logo.dart';
import '../../core/widgets/unify_motion.dart';

/// Option A — **Live Bento Assembly** first-login setup screen.
/// Shows the Unify mark inside an animated circular progress ring (`0.25 -> 1.0`)
/// above a frosted 4-card mini Home Bento preview (`Session & Profile`,
/// `Attendance`, `Timetable`, `Notices`) that snaps into place stage by stage.
/// Fully respects `MediaQuery.maybeDisableAnimationsOf(context)`.
class FirstLoginSyncView extends StatefulWidget {
  const FirstLoginSyncView({
    super.key,
    required this.stage,
    required this.progress,
  });

  final String stage;
  final double progress;

  @override
  State<FirstLoginSyncView> createState() => _FirstLoginSyncViewState();
}

class _FirstLoginSyncViewState extends State<FirstLoginSyncView> {
  static const List<String> _tips = [
    'Swipe the Home card to preview your next class or meal.',
    'Tap the QR button anytime for your instant Mess Pass.',
    'Tap any class card to see attendance bunk impact.',
    'Credentials stay encrypted strictly on this device.',
    'Use Attendance → Predictor to plan up to 30 days ahead.',
  ];

  Timer? _tipTimer;
  Timer? _pulseTimer;
  int _tipIndex = 0;
  bool _pulseHigh = false;
  bool _timersRunning = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = isReducedMotion(context);
    if (!reduced && !_timersRunning) {
      _timersRunning = true;
      _tipTimer = Timer.periodic(const Duration(milliseconds: 3500), (_) {
        if (!mounted) return;
        setState(() => _tipIndex = (_tipIndex + 1) % _tips.length);
      });
      _pulseTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
        if (!mounted) return;
        setState(() => _pulseHigh = !_pulseHigh);
      });
    } else if (reduced && _timersRunning) {
      _stopTimers();
    }
  }

  void _stopTimers() {
    _tipTimer?.cancel();
    _tipTimer = null;
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _timersRunning = false;
  }

  @override
  void dispose() {
    _stopTimers();
    super.dispose();
  }

  /// Resolves active Phase-1 step (`0`: Session, `1`: Attendance, `2`: Timetable,
  /// `3`: Notices/Profile, `4`: Complete!).
  int _resolveActiveStep(String rawStage, double progress) {
    final s = rawStage.toLowerCase();
    if (progress >= 0.99 || s.contains('ready')) return 4;
    if (s.contains('finaliz') ||
        s.contains('profile') ||
        s.contains('notice') ||
        progress >= 0.85) {
      return 3;
    }
    if (s.contains('map') || s.contains('timetable') || progress >= 0.65) {
      return 2;
    }
    if (s.contains('build') || s.contains('attendance') || progress >= 0.38) {
      return 1;
    }
    return 0;
  }

  String _cleanStatus(String rawStage, int activeStep) {
    final trimmed = rawStage.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return switch (activeStep) {
      0 => 'Verifying session...',
      1 => 'Building attendance...',
      2 => 'Mapping timetable...',
      3 => 'Finalizing workspace...',
      _ => 'Workspace ready',
    };
  }

  @override
  Widget build(BuildContext context) {
    final reduced = isReducedMotion(context);
    final isDark = CuPalette.isDark(context);
    final blue = CuPalette.blue(context);
    final green = CuPalette.green(context);
    final orange = CuPalette.orange(context);
    final indigo = CuPalette.indigoColor(context);

    final activeStep = _resolveActiveStep(widget.stage, widget.progress);
    final targetRing = widget.progress.clamp(0.18, 1.0);

    final bentoCards = [
      (
        title: 'Session & Profile',
        subtitle: 'Secure CUIMS link',
        icon: Icons.verified_user_rounded,
        color: blue,
        previewBars: const [0.76, 0.52],
      ),
      (
        title: 'Attendance',
        subtitle: 'Live targets',
        icon: Icons.fact_check_rounded,
        color: green,
        previewBars: const [0.88, 0.64],
      ),
      (
        title: 'Timetable',
        subtitle: "Today's schedule",
        icon: Icons.calendar_today_rounded,
        color: orange,
        previewBars: const [0.70, 0.82],
      ),
      (
        title: 'Notices',
        subtitle: 'Campus feed',
        icon: Icons.notifications_rounded,
        color: indigo,
        previewBars: const [0.80, 0.45],
      ),
    ];

    return Container(
      color: isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas,
      width: double.infinity,
      height: double.infinity,
      child: LayoutBuilder(
        builder: (_, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  (constraints.maxHeight - 36).clamp(0.0, double.infinity),
            ),
            child: IntrinsicHeight(
              child: Column(
                children: [
                  const Spacer(flex: 2),
                  // Unify logo surrounded by smooth animated Phase-1 progress ring
                  SizedBox(
                    width: 96,
                    height: 96,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0.25, end: targetRing),
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 420),
                          curve: Curves.easeOutCubic,
                          builder: (_, val, __) => CustomPaint(
                            size: const Size(96, 96),
                            painter: _SetupProgressRingPainter(
                              progress: val,
                              trackColor: CuPalette.secondaryFill(context),
                              startColor: blue,
                              endColor: activeStep >= 4
                                  ? green
                                  : const Color(0xFF5856D6),
                            ),
                          ),
                        ),
                        UnifyLogoMark(
                          size: 64,
                          showSquircle: true,
                          isBusy: !reduced && activeStep < 4,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    activeStep >= 4 ? 'Workspace Ready' : 'Setting up Unify',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                      color: CuPalette.label(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedSwitcher(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    child: Text(
                      _cleanStatus(widget.stage, activeStep),
                      key: ValueKey('bento-status-$activeStep-${widget.stage}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Frosted mini-preview of the Unify Home Bento layout
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1C1C1E).withValues(alpha: 0.72)
                                : Colors.white.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.10)
                                  : Colors.black.withValues(alpha: 0.06),
                              width: 0.8,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Miniature header pill mimicking the real Home bar
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(4, 0, 4, 10),
                                child: Row(
                                  children: [
                                    Text(
                                      'HOME PREVIEW',
                                      style: CuType.kicker.copyWith(
                                        fontSize: 10,
                                        color: CuPalette.tertiaryLabel(context),
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      '${math.min(activeStep, 4)}/4',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: activeStep >= 4 ? green : blue,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: _BentoAssemblyTile(
                                      title: bentoCards[0].title,
                                      subtitle: bentoCards[0].subtitle,
                                      icon: bentoCards[0].icon,
                                      accent: bentoCards[0].color,
                                      previewBars: bentoCards[0].previewBars,
                                      isDone: activeStep > 0,
                                      isActive: activeStep == 0,
                                      pulseHigh: !reduced && _pulseHigh,
                                      reduced: reduced,
                                      doneColor: green,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _BentoAssemblyTile(
                                      title: bentoCards[1].title,
                                      subtitle: bentoCards[1].subtitle,
                                      icon: bentoCards[1].icon,
                                      accent: bentoCards[1].color,
                                      previewBars: bentoCards[1].previewBars,
                                      isDone: activeStep > 1,
                                      isActive: activeStep == 1,
                                      pulseHigh: !reduced && _pulseHigh,
                                      reduced: reduced,
                                      doneColor: green,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _BentoAssemblyTile(
                                      title: bentoCards[2].title,
                                      subtitle: bentoCards[2].subtitle,
                                      icon: bentoCards[2].icon,
                                      accent: bentoCards[2].color,
                                      previewBars: bentoCards[2].previewBars,
                                      isDone: activeStep > 2,
                                      isActive: activeStep == 2,
                                      pulseHigh: !reduced && _pulseHigh,
                                      reduced: reduced,
                                      doneColor: green,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _BentoAssemblyTile(
                                      title: bentoCards[3].title,
                                      subtitle: bentoCards[3].subtitle,
                                      icon: bentoCards[3].icon,
                                      accent: bentoCards[3].color,
                                      previewBars: bentoCards[3].previewBars,
                                      isDone: activeStep > 3,
                                      isActive: activeStep == 3,
                                      pulseHigh: !reduced && _pulseHigh,
                                      reduced: reduced,
                                      doneColor: green,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  const Spacer(flex: 3),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'TIP',
                          style: CuType.kicker.copyWith(
                            fontSize: 10.5,
                            color: CuPalette.tertiaryLabel(context),
                          ),
                        ),
                        const SizedBox(height: 4),
                        AnimatedSwitcher(
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 380),
                          child: Text(
                            _tips[_tipIndex],
                            key: ValueKey('bento-tip-$_tipIndex'),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.2,
                              height: 1.35,
                              fontWeight: FontWeight.w500,
                              color: CuPalette.secondaryLabel(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SetupProgressRingPainter extends CustomPainter {
  const _SetupProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.startColor,
    required this.endColor,
  });

  final double progress;
  final Color trackColor;
  final Color startColor;
  final Color endColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 3.5;
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final circleRect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = trackColor,
    );

    final sweep = (progress.clamp(0.0, 1.0)) * math.pi * 2;
    if (sweep <= 0.01) return;

    canvas.drawArc(
      circleRect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: -math.pi / 2,
          endAngle: math.pi * 1.5,
          colors: [startColor, endColor, startColor],
          stops: const [0.0, 0.72, 1.0],
        ).createShader(circleRect),
    );
  }

  @override
  bool shouldRepaint(covariant _SetupProgressRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.startColor != startColor ||
      old.endColor != endColor;
}

class _BentoAssemblyTile extends StatelessWidget {
  const _BentoAssemblyTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.previewBars,
    required this.isDone,
    required this.isActive,
    required this.pulseHigh,
    required this.reduced,
    required this.doneColor,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final List<double> previewBars;
  final bool isDone;
  final bool isActive;
  final bool pulseHigh;
  final bool reduced;
  final Color doneColor;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final animDur = reduced ? Duration.zero : const Duration(milliseconds: 360);
    final baseBg = isDark
        ? (isDone ? const Color(0xFF2C2C2E) : const Color(0xFF222224))
        : (isDone ? Colors.white : const Color(0xFFF6F6F9));
    final borderColor = isDone
        ? accent.withValues(alpha: isDark ? 0.45 : 0.30)
        : isActive
            ? accent.withValues(alpha: pulseHigh ? 0.65 : 0.28)
            : CuPalette.separator(context).withValues(alpha: 0.4);
    final shimmerAlpha = isDone
        ? (isDark ? 0.34 : 0.24)
        : isActive
            ? (pulseHigh ? 0.26 : 0.12)
            : 0.10;

    return AnimatedSlide(
      offset: isDone || isActive ? Offset.zero : const Offset(0, 0.08),
      duration: animDur,
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: isDone ? 1.0 : (isActive ? 0.985 : 0.92),
        duration: animDur,
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: isDone ? 1.0 : (isActive ? 0.96 : 0.50),
          duration: animDur,
          child: AnimatedContainer(
            duration: reduced ? Duration.zero : const Duration(milliseconds: 300),
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: baseBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor, width: isActive || isDone ? 1.0 : 0.6),
              boxShadow: isDone
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: isDark ? 0.16 : 0.09),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDone ? 0.18 : 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, size: 16, color: accent),
                    ),
                    const Spacer(),
                    AnimatedSwitcher(
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      child: isDone
                          ? Icon(
                              Icons.check_circle_rounded,
                              key: const ValueKey('done'),
                              size: 16,
                              color: doneColor,
                            )
                          : isActive
                              ? Container(
                                  key: const ValueKey('active'),
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: accent.withValues(
                                      alpha: pulseHigh ? 1.0 : 0.45,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                )
                              : const SizedBox(
                                  key: ValueKey('pending'),
                                  width: 16,
                                  height: 16,
                                ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.15,
                    color: CuPalette.label(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < previewBars.length; i++) ...[
                  if (i > 0) const SizedBox(height: 5),
                  FractionallySizedBox(
                    widthFactor: previewBars[i],
                    alignment: Alignment.centerLeft,
                    child: AnimatedContainer(
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 360),
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: (isDone ? accent : CuPalette.secondaryLabel(context))
                            .withValues(alpha: shimmerAlpha),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
