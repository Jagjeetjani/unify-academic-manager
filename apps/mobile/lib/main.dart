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

class _CuPulseAppState extends ConsumerState<CuPulseApp> {
  final Completer<void> _minAnimDone = Completer<void>();
  bool _showBootSplash = true;

  @override
  void initState() {
    super.initState();
    // Skip boot splash automatically when state is already hydrated (e.g. widget tests).
    if (ref.read(appControllerProvider).isInitialized) {
      _showBootSplash = false;
      _minAnimDone.complete();
      Future.microtask(
        () => ref.read(appControllerProvider.notifier).bootstrap(),
      );
      return;
    }

    // Run AppController.bootstrap() and the 1150ms UnifyBootScreen in parallel
    // so neither cuts the other off before smoothly cross-fading into the app.
    Future.microtask(() async {
      final bootstrapFuture =
          ref.read(appControllerProvider.notifier).bootstrap();
      await Future.wait([bootstrapFuture, _minAnimDone.future]);
      if (!mounted) return;
      ref.read(homeEntranceSeqProvider.notifier).state++;
      setState(() => _showBootSplash = false);
    });
  }

  void _onBootAnimComplete() {
    if (!_minAnimDone.isCompleted) {
      _minAnimDone.complete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final router = ref.watch(routerProvider);
    final choice = state.preferences.themeChoice;
    final darkTheme =
        choice == AppThemeChoice.amoled ? CuTheme.amoled() : CuTheme.dark();
    final themeMode = CuTheme.themeModeFor(choice);

    final showSplash = _showBootSplash;

    return MaterialApp.router(
      title: 'Unify',
      debugShowCheckedModeBanner: false,
      theme: CuTheme.light(),
      darkTheme: darkTheme,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        final appChild = child ?? const SizedBox.shrink();
        return AnimatedSwitcher(
          duration:
              reduced ? Duration.zero : const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          transitionBuilder: (widget, animation) {
            final isIncomingApp = widget.key == const ValueKey('app_shell');
            if (!isIncomingApp || reduced) {
              return FadeTransition(opacity: animation, child: widget);
            }
            return FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.985, end: 1.0).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                ),
                child: widget,
              ),
            );
          },
          child: showSplash
              ? UnifyBootScreen(
                  key: const ValueKey('boot_splash'),
                  onSequenceComplete: _onBootAnimComplete,
                )
              : KeyedSubtree(
                  key: const ValueKey('app_shell'),
                  child: appChild,
                ),
        );
      },
    );
  }
}
