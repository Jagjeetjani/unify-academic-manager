import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/unify_motion.dart';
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
    with WidgetsBindingObserver {
  static const Duration _lockGraceWindow = Duration(seconds: 15);
  DateTime? _pausedAt;
  double _tabFadeKey = 0;
  int _lastIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

    return Scaffold(
      body: Column(
        children: [
          if (state.isSyncing) ...[
            SafeArea(
              bottom: false,
              child: LinearProgressIndicator(
                minHeight: 2.5,
                value: state.syncProgress > 0 && state.syncProgress < 1
                    ? state.syncProgress
                    : null,
              ),
            ),
            if (state.syncStage.isNotEmpty)
              Container(
                width: double.infinity,
                color: CuPalette.secondaryFill(context),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Text(
                  state.syncStage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ),
          ],
          if (!state.isSyncing && state.errorMessage != null)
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
                        state.errorMessage!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: CuPalette.red(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (state.errorMessage!
                        .toLowerCase()
                        .contains('session expired'))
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
              state.errorMessage == null &&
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
                // Authentic iOS 26 Floating Liquid Glass Dock + Detached Mess QR button
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 12 + bottomInset,
                  child: Row(
                    children: [
                      Expanded(
                        child: _LiquidGlassTabCapsule(
                          selectedIndex: widget.navigationShell.currentIndex,
                          unreadMoreCount: badges,
                          onSelect: (idx) {
                            HapticFeedback.selectionClick();
                            widget.navigationShell.goBranch(
                              idx,
                              initialLocation:
                                  idx == widget.navigationShell.currentIndex,
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      _LiquidGlassQrButton(
                        onTap: () => showMessPassSheet(context),
                      ),
                    ],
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
  });

  final int selectedIndex;
  final int unreadMoreCount;
  final ValueChanged<int> onSelect;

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
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: border, width: 0.8),
            ),
            child: Stack(
              children: [
                // Sliding frosted active pill gliding smoothly across all 5 tabs
                AnimatedAlign(
                  alignment: Alignment(
                    -1.0 + (2.0 * selectedIndex.clamp(0, _items.length - 1) / (_items.length - 1)),
                    0,
                  ),
                  duration: isReducedMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  child: FractionallySizedBox(
                    widthFactor: 1 / _items.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: activePill,
                        borderRadius: BorderRadius.circular(26),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < _items.length; i++)
                      Expanded(
                        child: _GlassTabItem(
                          icon: i == selectedIndex ? _items[i].$2 : _items[i].$1,
                          label: _items[i].$3,
                          selected: i == selectedIndex,
                          activeColor: activeColor,
                          inactiveColor: inactiveColor,
                          badgeCount: i == 4 ? unreadMoreCount : 0,
                          onTap: () => onSelect(i),
                        ),
                      ),
                  ],
                ),
              ],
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
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? activeColor : inactiveColor;
    final reduced = isReducedMotion(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              (selected && !reduced)
                  ? TweenAnimationBuilder<double>(
                      key: ValueKey('tab-icon-$label-active'),
                      tween: Tween<double>(begin: 0.90, end: 1.0),
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutBack,
                      builder: (_, s, child) =>
                          Transform.scale(scale: s, child: child),
                      child: Icon(icon, size: 21, color: fg),
                    )
                  : Icon(icon, size: 21, color: fg),
              if (badgeCount > 0)
                Positioned(
                  right: -5,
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
          ),
          const SizedBox(height: 2),
          AnimatedDefaultTextStyle(
            duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
            style: TextStyle(
              fontSize: 9.8,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: fg,
              letterSpacing: -0.1,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
            ),
          ),
        ],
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
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: Border.all(color: border, width: 0.8),
              ),
              child: Icon(
                Icons.qr_code_2_rounded,
                size: 25,
                color: CuPalette.label(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
