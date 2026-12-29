import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/widgets/unify_logo.dart';

/// 60fps launch splash fading/settling the seamless `Unify` squircle logo (`~860ms`)
/// followed by a crisp staggered fade + upward slide (`~290ms`) for `Unify`
/// and `Unified Campus Hub`.
class UnifyBootScreen extends StatefulWidget {
  const UnifyBootScreen({
    super.key,
    required this.onSequenceComplete,
  });

  final VoidCallback onSequenceComplete;

  @override
  State<UnifyBootScreen> createState() => _UnifyBootScreenState();
}

class _UnifyBootScreenState extends State<UnifyBootScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );
  bool _reported = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_reported) {
        _reported = true;
        widget.onSequenceComplete();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (disableAnim) {
        _ctrl.value = 1.0;
        if (!_reported) {
          _reported = true;
          widget.onSequenceComplete();
        }
      } else {
        _ctrl.forward();
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final bg = isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas;

    return Scaffold(
      backgroundColor: bg,
      body: Center(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final logoT = (_ctrl.value / 0.75).clamp(0.0, 1.0); // 0..862ms
            final titleT = Curves.easeOutCubic.transform(
              ((_ctrl.value - 0.70) / 0.25).clamp(0.0, 1.0),
            );
            final subT = Curves.easeOutCubic.transform(
              ((_ctrl.value - 0.77) / 0.23).clamp(0.0, 1.0),
            );

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                UnifyLogoMark(
                  size: 88,
                  progress: logoT,
                  showSquircle: true,
                ),
                const SizedBox(height: 20),
                Opacity(
                  opacity: titleT,
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - titleT) * 6.0),
                    child: Text(
                      'Unify',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Opacity(
                  opacity: subT,
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - subT) * 6.0),
                    child: Text(
                      'Unified Campus Hub',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
