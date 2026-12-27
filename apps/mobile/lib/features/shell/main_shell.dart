import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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

    return Scaffold(
      body: Column(
        children: [
          if (state.isSyncing) const LinearProgressIndicator(minHeight: 2.5),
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
