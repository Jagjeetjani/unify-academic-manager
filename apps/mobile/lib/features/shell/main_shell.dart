import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../onboarding/biometric_lock_overlay.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> with WidgetsBindingObserver {
  static const Duration _lockGraceWindow = Duration(seconds: 15);
  DateTime? _pausedAt;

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

    return Scaffold(
      body: Column(
        children: [
          if (state.isSyncing) ...[
            LinearProgressIndicator(
              minHeight: 2.5,
              value: state.syncProgress > 0 && state.syncProgress < 1
                  ? state.syncProgress
                  : null,
            ),
            if (state.syncStage.isNotEmpty)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Text(
                  state.syncStage,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
          if (!state.isSyncing && state.errorMessage != null)
            SafeArea(
              bottom: false,
              child: Container(
                width: double.infinity,
                color: CuPalette.danger.withValues(alpha: 0.12),
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 16, color: CuPalette.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.errorMessage!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: CuPalette.danger, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (state.errorMessage!.toLowerCase().contains('session expired'))
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: CuPalette.danger,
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
                      icon: const Icon(Icons.close_rounded, size: 16, color: CuPalette.danger),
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
                color: CuPalette.warning.withValues(alpha: 0.12),
                padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, size: 16, color: CuPalette.warning),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.syncWarnings.length == 1
                            ? state.syncWarnings.first
                            : '${state.syncWarnings.length} sections kept cached: ${state.syncWarnings.first}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: CuPalette.warning, fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: ctrl.dismissSyncWarnings,
                      icon: const Icon(Icons.close_rounded, size: 16, color: CuPalette.warning),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: widget.navigationShell),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: (idx) => widget.navigationShell.goBranch(
          idx,
          initialLocation: idx == widget.navigationShell.currentIndex,
        ),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          const NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check_rounded),
            label: 'Attendance',
          ),
          const NavigationDestination(
            icon: Icon(Icons.calendar_view_day_outlined),
            selectedIcon: Icon(Icons.calendar_view_day_rounded),
            label: 'Timetable',
          ),
          const NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school_rounded),
            label: 'Academics',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: badges > 0,
              label: Text('$badges'),
              child: const Icon(Icons.grid_view_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: badges > 0,
              label: Text('$badges'),
              child: const Icon(Icons.grid_view_rounded),
            ),
            label: 'More',
          ),
        ],
      ),
    );
  }
}
