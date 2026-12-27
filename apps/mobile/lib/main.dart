import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/state/app_controller.dart';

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
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(appControllerProvider.notifier).bootstrap());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final router = ref.watch(routerProvider);
    final choice = state.preferences.themeChoice;
    final darkTheme = choice == AppThemeChoice.amoled ? CuTheme.amoled() : CuTheme.dark();

    if (!state.isInitialized) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: CuTheme.light(),
        darkTheme: darkTheme,
        home: const Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.bolt_rounded, size: 48, color: CuPalette.brand),
                SizedBox(height: 12),
                Text('CU Pulse', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                SizedBox(height: 18),
                SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
              ],
            ),
          ),
        ),
      );
    }

    return MaterialApp.router(
      title: 'CU Pulse',
      debugShowCheckedModeBanner: false,
      theme: CuTheme.light(),
      darkTheme: darkTheme,
      themeMode: CuTheme.themeModeFor(choice),
      routerConfig: router,
    );
  }
}
