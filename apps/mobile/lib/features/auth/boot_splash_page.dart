import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/widgets/unify_logo.dart';

/// 60fps cold-boot splash:
/// - `0..520ms`: woven cyan-and-white ribbons draw in (`UnifyColdBootLogoMark`)
/// - `520..660ms`: smooth `140ms` cross-dissolve into seamless `unify_app_icon.png`
/// - `620..920ms`: crisp staggered fade + upward slide for `Unify` & `Unified Campus Hub`
/// - `920..1150ms`: brief crisp settle before Pass 3N `220ms` `FadeTransition` to Home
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
            final ms = _ctrl.value * 1150.0;
            // 0..520ms ribbon weave-in
            final ribbonT = (ms / 520.0).clamp(0.0, 1.0);
            // 520..660ms (140ms) cross-dissolve into seamless unify_app_icon.png
            final crossFadeT = ((ms - 520.0) / 140.0).clamp(0.0, 1.0);
            // Staggered wordmark entrance
            final titleT = Curves.easeOutCubic.transform(
              ((ms - 620.0) / 240.0).clamp(0.0, 1.0),
            );
            final subT = Curves.easeOutCubic.transform(
              ((ms - 700.0) / 230.0).clamp(0.0, 1.0),
            );

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                UnifyColdBootLogoMark(
                  size: 88,
                  ribbonProgress: ribbonT,
                  crossFadeProgress: crossFadeT,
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
