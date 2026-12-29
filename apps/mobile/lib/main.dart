import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/state/app_controller.dart';
import 'features/auth/boot_splash_page.dart';
import 'features/dashboard/home_entrance.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: CuPulseApp()));
}

class CuPulseApp extends ConsumerStatefulWidget {
  const CuPulseApp({super.key});

  @override
  ConsumerState<CuPulseApp> createState() => _CuPulseAppState();
}

class _CuPulseAppState extends ConsumerState<CuPulseApp>
    with SingleTickerProviderStateMixin {
  final Completer<void> _minAnimDone = Completer<void>();
  bool _bootstrapDone = false;
  bool _bootDismissed = false;
  bool _entranceTriggered = false;
  AnimationController? _bootFadeCtrl;

  @override
  void initState() {
    super.initState();
    // Skip boot splash automatically when state is already hydrated (e.g. widget tests).
    if (ref.read(appControllerProvider).isInitialized) {
      _bootstrapDone = true;
      _bootDismissed = true;
      _minAnimDone.complete();
      Future.microtask(
        () => ref.read(appControllerProvider.notifier).bootstrap(),
      );
      return;
    }

    // Run AppController.bootstrap() and the 1150ms UnifyBootScreen in parallel.
    // Once bootstrap finishes, MainShell/DashboardPage mount underneath the boot
    // overlay so frame 0 is laid out cleanly before the fade-out begins.
    Future.microtask(() async {
      await ref.read(appControllerProvider.notifier).bootstrap();
      if (!mounted) return;
      setState(() => _bootstrapDone = true);
      await _minAnimDone.future;
      if (!mounted) return;
      _startBootDissolve();
    });
  }

  void _triggerHomeEntranceOnce() {
    if (_entranceTriggered) return;
    _entranceTriggered = true;
    ref.read(homeEntranceSeqProvider.notifier).state++;
  }

  void _startBootDissolve() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      _triggerHomeEntranceOnce();
      setState(() => _bootDismissed = true);
      return;
    }
    setState(() {
      _bootFadeCtrl = AnimationController(
        vsync: this,
        duration: Duration(milliseconds: kBootDissolveMs.round()),
      )
        ..addListener(() {
          final ctrl = _bootFadeCtrl;
          if (ctrl == null) return;
          // Fire Home reveal early (~38% dissolve) so there is zero dead gap
          // and zero abrupt cut as the logo pulls forward and fades out.
          if (ctrl.value >= kBootOverlapProgress && !_entranceTriggered) {
            _triggerHomeEntranceOnce();
          }
        })
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            _triggerHomeEntranceOnce();
            setState(() => _bootDismissed = true);
          }
        })
        ..forward();
    });
  }

  void _onBootAnimComplete() {
    if (!_minAnimDone.isCompleted) {
      _minAnimDone.complete();
    }
  }

  @override
  void dispose() {
    _bootFadeCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final router = ref.watch(routerProvider);
    final choice = state.preferences.themeChoice;
    final darkTheme =
        choice == AppThemeChoice.amoled ? CuTheme.amoled() : CuTheme.dark();
    final themeMode = CuTheme.themeModeFor(choice);

    return MaterialApp.router(
      title: 'Unify',
      debugShowCheckedModeBanner: false,
      theme: CuTheme.light(),
      darkTheme: darkTheme,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        final appChild = child ?? const SizedBox.shrink();
        if (_bootDismissed) return appChild;

        final fadeCtrl = _bootFadeCtrl;
        final fadeAnim = fadeCtrl ?? const AlwaysStoppedAnimation<double>(0.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            // Mount app shell underneath as soon as bootstrap completes so
            // MainShell & DashboardPage finish layout before splash dissolves.
            if (_bootstrapDone) appChild,
            IgnorePointer(
              ignoring: fadeCtrl != null,
              child: AnimatedBuilder(
                animation: fadeAnim,
                child: UnifyBootScreen(
                  key: const ValueKey('boot_splash'),
                  onSequenceComplete: _onBootAnimComplete,
                ),
                builder: (_, splash) {
                  final raw = fadeCtrl == null
                      ? 0.0
                      : kUnifyGlideCurve.transform(fadeAnim.value);
                  // Depth-pull exit: gently push the logo & backdrop forward
                  // (1.0 -> 1.08) while dissolving cleanly across all themes.
                  final opacity = (1.0 - raw).clamp(0.0, 1.0);
                  final scale = 1.0 + 0.08 * raw;
                  return Opacity(
                    key: const ValueKey('boot-exit-opacity'),
                    opacity: opacity,
                    child: Transform.scale(
                      key: const ValueKey('boot-exit-scale'),
                      scale: scale,
                      child: splash,
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
