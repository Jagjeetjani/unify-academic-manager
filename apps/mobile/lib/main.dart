import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/state/app_controller.dart';
import 'features/auth/boot_splash_page.dart';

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
  bool _showBootSplash = true;
  bool _bootAnimDone = false;

  @override
  void initState() {
    super.initState();
    // Skip boot splash automatically when state is already hydrated (e.g. widget tests).
    if (ref.read(appControllerProvider).isInitialized) {
      _showBootSplash = false;
      _bootAnimDone = true;
    }
    Future.microtask(() => ref.read(appControllerProvider.notifier).bootstrap());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final router = ref.watch(routerProvider);
    final choice = state.preferences.themeChoice;
    final darkTheme =
        choice == AppThemeChoice.amoled ? CuTheme.amoled() : CuTheme.dark();
    final themeMode = CuTheme.themeModeFor(choice);

    final showSplash = _showBootSplash && (!_bootAnimDone || !state.isInitialized);

    if (showSplash) {
      return MaterialApp(
        title: 'Unify',
        debugShowCheckedModeBanner: false,
        theme: CuTheme.light(),
        darkTheme: darkTheme,
        themeMode: themeMode,
        home: UnifyBootScreen(
          onSequenceComplete: () {
            if (!mounted) return;
            setState(() {
              _bootAnimDone = true;
              if (ref.read(appControllerProvider).isInitialized) {
                _showBootSplash = false;
              }
            });
          },
        ),
      );
    }

    return MaterialApp.router(
      title: 'Unify',
      debugShowCheckedModeBanner: false,
      theme: CuTheme.light(),
      darkTheme: darkTheme,
      themeMode: themeMode,
      routerConfig: router,
    );
  }
}
