import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/unify_motion.dart';
import '../dashboard/home_entrance.dart';
import '../mess/mess_pass_sheet.dart';
import '../onboarding/biometric_lock_overlay.dart';

/// Recommended bottom scroll padding inside shell tabs so the last item rests
/// cleanly above the floating Liquid Glass dock.
const double kFloatingDockClearance = 104.0;

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const Duration _lockGraceWindow = Duration(seconds: 15);
  DateTime? _pausedAt;
  double _tabFadeKey = 0;
  int _lastIndex = 0;
  AnimationController? _entranceCtrl;
  int _playedEntranceSeq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = isReducedMotion(context);
    final seq = ref.read(homeEntranceSeqProvider);
    if (reduced) {
      _entranceCtrl?.value = 1.0;
      _playedEntranceSeq = seq;
    } else if (_entranceCtrl == null) {
      _entranceCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 560),
        value: seq > 0 && _playedEntranceSeq != seq ? 0.0 : 1.0,
      );
      if (seq > 0 && _playedEntranceSeq != seq) {
        _playedEntranceSeq = seq;
        _entranceCtrl!.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _entranceCtrl?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed && _pausedAt != null) {
      final elapsed = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      final appState = ref.read(appControllerProvider);
      if (elapsed >= _lockGraceWindow &&
          appState.preferences.biometricLockEnabled &&
          appState.hasSession) {
        ref.read(appControllerProvider.notifier).setUnlocked(false);
      }
    }
  }

  static bool _isSilentCooldownMessage(String? msg) {
    if (msg == null || msg.isEmpty) return false;
    final low = msg.toLowerCase();
    return low.contains('recently synced') ||
        low.contains('please wait') ||
        low.contains('rate limit') ||
        low.contains('cooldown');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    if (!state.isUnlocked) {
      return const BiometricLockOverlay();
    }
    final badges = state.unreadAlertsCount + state.unreadNoticesCount;
    final ctrl = ref.read(appControllerProvider.notifier);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final currentIndex = widget.navigationShell.currentIndex;
    if (_lastIndex != currentIndex) {
      _lastIndex = currentIndex;
      _tabFadeKey += 1;
    }
    final reduced = isReducedMotion(context);
    ref.listen<int>(homeEntranceSeqProvider, (prev, next) {
      if (next <= 0 || next == _playedEntranceSeq) return;
      _playedEntranceSeq = next;
      if (reduced || _entranceCtrl == null) {
        _entranceCtrl?.value = 1.0;
      } else {
        _entranceCtrl!.forward(from: 0.0);
      }
    });
    final entranceAnim =
        _entranceCtrl ?? const AlwaysStoppedAnimation<double>(1.0);
    final visibleError =
        _isSilentCooldownMessage(state.errorMessage) ? null : state.errorMessage;

    return Scaffold(
      body: Column(
        children: [
          if (!state.isSyncing && visibleError != null)
            SafeArea(
              bottom: false,
              child: Container(
                width: double.infinity,
                color: CuPalette.red(context).withValues(alpha: 0.12),
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 16,
                      color: CuPalette.red(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        visibleError,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: CuPalette.red(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (visibleError.toLowerCase().contains('session expired'))
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: CuPalette.red(context),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          ctrl.dismissError();
                          context.push('/login');
                        },
                        child: const Text('Sign in'),
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: ctrl.dismissError,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: CuPalette.red(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (!state.isSyncing &&
              visibleError == null &&
              state.syncWarnings.isNotEmpty)
            SafeArea(
              bottom: false,
              child: Container(
                width: double.infinity,
                color: CuPalette.orange(context).withValues(alpha: 0.12),
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: CuPalette.orange(context),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.syncWarnings.length == 1
                            ? state.syncWarnings.first
                            : '${state.syncWarnings.length} sections kept cached: ${state.syncWarnings.first}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: CuPalette.orange(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: ctrl.dismissSyncWarnings,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: CuPalette.orange(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                reduced
                    ? widget.navigationShell
                    : TweenAnimationBuilder<double>(
                        key: ValueKey(_tabFadeKey),
                        tween: Tween<double>(begin: 0.72, end: 1.0),
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOutCubic,
                        builder: (_, opacity, child) =>
                            Opacity(opacity: opacity, child: child),
                        child: widget.navigationShell,
                      ),
                // Authentic iOS 26 Floating Liquid Glass Dock (Beat 4 entrance: slide up, expand active pill, pop QR)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12 + bottomInset,
                  child: AnimatedBuilder(
                    animation: entranceAnim,
                    builder: (_, __) {
                      final master = reduced ? 1.0 : entranceAnim.value;
                      final dockT = entranceBeat(master, 140, 420);
                      final expandT = entranceBeat(master, 240, 460);
                      final qrScaleRaw = entranceBeat(
                        master,
                        195,
                        460,
                        curve: Curves.easeOutBack,
                      );
                      final qrScale = (0.85 + 0.15 * qrScaleRaw).clamp(0.85, 1.04);
                      final qrOpacity = entranceBeat(master, 195, 360);

                      final capsule = Opacity(
                        opacity: dockT.clamp(0.0, 1.0),
                        child: Transform.translate(
                          offset: Offset(0, (1.0 - dockT) * 28.0),
                          child: _LiquidGlassTabCapsule(
                            selectedIndex: widget.navigationShell.currentIndex,
                            unreadMoreCount: badges,
                            activeExpand:
                                widget.navigationShell.currentIndex == 0
                                    ? expandT
                                    : 1.0,
                            onSelect: (idx) {
                              HapticFeedback.selectionClick();
                              widget.navigationShell.goBranch(
                                idx,
                                initialLocation: idx ==
                                    widget.navigationShell.currentIndex,
                              );
                            },
                          ),
                        ),
                      );

                      if (state.preferences.isDayScholar) {
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 380),
                            child: capsule,
                          ),
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: capsule),
                          const SizedBox(width: 8),
                          Opacity(
                            opacity: qrOpacity.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: qrScale,
                              child: _LiquidGlassQrButton(
                                onTap: () => showMessPassSheet(context),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LiquidGlassTabCapsule extends StatelessWidget {
  const _LiquidGlassTabCapsule({
    required this.selectedIndex,
    required this.unreadMoreCount,
    required this.onSelect,
    this.activeExpand = 1.0,
  });

  final int selectedIndex;
  final int unreadMoreCount;
  final ValueChanged<int> onSelect;
  final double activeExpand;

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Home'),
    (Icons.fact_check_outlined, Icons.fact_check_rounded, 'Attendance'),
    (Icons.calendar_today_outlined, Icons.calendar_today_rounded, 'Timetable'),
    (Icons.school_outlined, Icons.school_rounded, 'Academics'),
    (Icons.grid_view_outlined, Icons.grid_view_rounded, 'More'),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final fill = isDark
        ? const Color(0xFF1C1C1E).withValues(alpha: 0.78)
        : Colors.white.withValues(alpha: 0.78);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.65);
    final activePill = isDark
        ? Colors.white.withValues(alpha: 0.13)
        : Colors.black.withValues(alpha: 0.06);
    final activeColor = CuPalette.blue(context);
    final inactiveColor = isDark
        ? const Color(0xFFB0B0B7)
        : const Color(0xFF48484A);

    final reduced = isReducedMotion(context);
    final animDur = reduced ? Duration.zero : const Duration(milliseconds: 260);
    final activeIdx = selectedIndex.clamp(0, _items.length - 1);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.10),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            height: 58,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: border, width: 0.8),
            ),
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final totalW = constraints.maxWidth;
                final activeLabel = _items[activeIdx].$3;
                final labelStyle = TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  height: 1.05,
                );
                // Measure exact intrinsic width of active label via TextPainter
                // so short tabs (`Home`, `More`) sit snugly while longer tabs
                // (`Attendance`, `Academics`) get generous breathing room.
                final tp = TextPainter(
                  text: TextSpan(text: activeLabel, style: labelStyle),
                  maxLines: 1,
                  textDirection: Directionality.of(ctx),
                  textScaler: MediaQuery.textScalerOf(ctx),
                )..layout();
                final measuredLabelW = tp.width;
                tp.dispose();
                const iconW = 19.0;
                const iconLabelGap = 6.0;
                const pillHorizontalPadding = 26.0; // 13dp each side
                final rawActiveW = iconW +
                    iconLabelGap +
                    measuredLabelW +
                    pillHorizontalPadding;
                final minInactiveW = 44.0;
                final maxActiveW = (totalW - minInactiveW * (_items.length - 1))
                    .clamp(72.0, totalW);
                final targetActiveW = rawActiveW.clamp(72.0, maxActiveW);
                final compactActiveW =
                    (totalW / _items.length).clamp(minInactiveW, targetActiveW);
                final expandT = activeExpand.clamp(0.0, 1.0);
                final activeW = compactActiveW +
                    (targetActiveW - compactActiveW) * expandT;
                final inactiveW =
                    (totalW - activeW) / (_items.length - 1);

                final leftOffsets = <double>[];
                var cursor = 0.0;
                for (var i = 0; i < _items.length; i++) {
                  leftOffsets.add(cursor);
                  cursor += i == activeIdx ? activeW : inactiveW;
                }

                return Stack(
                  children: [
                    // Sliding, expanding frosted active pill behind selected tab
                    AnimatedPositioned(
                      duration: expandT < 0.999 ? Duration.zero : animDur,
                      curve: Curves.easeOutCubic,
                      left: leftOffsets[activeIdx],
                      top: 0,
                      bottom: 0,
                      width: activeW,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: activePill,
                          borderRadius: BorderRadius.circular(25),
                        ),
                      ),
                    ),
                    for (var i = 0; i < _items.length; i++)
                      AnimatedPositioned(
                        duration: expandT < 0.999 ? Duration.zero : animDur,
                        curve: Curves.easeOutCubic,
                        left: leftOffsets[i],
                        top: 0,
                        bottom: 0,
                        width: i == activeIdx ? activeW : inactiveW,
                        child: _GlassTabItem(
                          icon: i == activeIdx ? _items[i].$2 : _items[i].$1,
                          label: _items[i].$3,
                          selected: i == activeIdx,
                          activeColor: activeColor,
                          inactiveColor: inactiveColor,
                          badgeCount: i == 4 ? unreadMoreCount : 0,
                          labelReveal: i == activeIdx ? expandT : 1.0,
                          onTap: () => onSelect(i),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassTabItem extends StatelessWidget {
  const _GlassTabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.inactiveColor,
    required this.badgeCount,
    required this.onTap,
    this.labelReveal = 1.0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final int badgeCount;
  final VoidCallback onTap;
  final double labelReveal;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? activeColor : inactiveColor;
    final reduced = isReducedMotion(context);
    final iconWidget = Stack(
      clipBehavior: Clip.none,
      children: [
        (selected && !reduced)
            ? TweenAnimationBuilder<double>(
                key: ValueKey('tab-icon-$label-active'),
                tween: Tween<double>(begin: 0.90, end: 1.0),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                builder: (_, s, child) => Transform.scale(scale: s, child: child),
                child: Icon(icon, size: 19, color: fg),
              )
            : Icon(icon, size: 21, color: fg),
        if (badgeCount > 0)
          Positioned(
            right: -4,
            top: -3,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: CuPalette.red(context),
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: double.infinity,
          child: selected
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          iconWidget,
                          if (labelReveal > 0.08) ...[
                            SizedBox(width: 6 * labelReveal.clamp(0.0, 1.0)),
                            Opacity(
                              opacity: ((labelReveal - 0.12) / 0.88)
                                  .clamp(0.0, 1.0),
                              child: Text(
                                label,
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: fg,
                                  letterSpacing: -0.2,
                                  height: 1.05,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              : Center(child: iconWidget),
        ),
      ),
    );
  }
}

class _LiquidGlassQrButton extends StatelessWidget {
  const _LiquidGlassQrButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final fill = isDark
        ? const Color(0xFF1C1C1E).withValues(alpha: 0.78)
        : Colors.white.withValues(alpha: 0.78);
    final border = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.65);

    return CuPressable(
      scaleDown: 0.92,
      enableHaptic: true,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.10),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: border, width: 0.8),
              ),
              child: Icon(
                Icons.qr_code_2_rounded,
                size: 23,
                color: CuPalette.label(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
