import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/services/fcm_topic_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/widget_deep_link.dart';
import 'core/services/widget_sync_service.dart';
import 'core/state/app_controller.dart';
import 'core/widgets/cached_student_avatar.dart';
import 'core/widgets/unify_logo.dart';
import 'features/auth/boot_splash_page.dart';
import 'features/mess/mess_pass_sheet.dart';
import 'features/mess/weekly_mess_menu_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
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
  bool _fading = false;
  bool _postBootStarted = false;
  bool _logoPrecached = false;
  String? _pendingNotificationRoute;
  WidgetDeepLinkTarget? _pendingWidgetTarget;

  late final AnimationController _bootFadeCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  late final Animation<double> _bootFadeAnim = Tween<double>(
    begin: 1.0,
    end: 0.0,
  ).animate(CurvedAnimation(
    parent: _bootFadeCtrl,
    curve: Curves.easeOut,
  ));

  @override
  void initState() {
    super.initState();
    _bootFadeCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _bootDismissed = true);
        _runPostBootOnce();
      }
    });

    // Skip boot splash automatically when state is already hydrated (e.g. widget tests).
    if (ref.read(appControllerProvider).isInitialized) {
      _bootstrapDone = true;
      _bootDismissed = true;
      _minAnimDone.complete();
      Future.microtask(
        () => ref.read(appControllerProvider.notifier).bootstrap(),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _bindNotificationHandler();
          _bindWidgetDeepLinkHandler();
        }
      });
      return;
    }

    // Run bootstrap (deferring heavy silent refreshes until fade completes) and
    // the 1150ms boot logo animation in parallel.
    Future.microtask(() async {
      await ref
          .read(appControllerProvider.notifier)
          .bootstrap(deferPostBootTasks: true);
      if (!mounted) return;
      setState(() => _bootstrapDone = true);
      // Wait for MainShell / DashboardPage to finish their first layout + raster
      // pass silently behind UnifyBootScreen before starting the fade.
      final firstFrameCompleter = Completer<void>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!firstFrameCompleter.isCompleted) firstFrameCompleter.complete();
      });
      await Future.wait([_minAnimDone.future, firstFrameCompleter.future]);
      if (!mounted) return;
      _startBootFade();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_logoPrecached) {
      _logoPrecached = true;
      precacheImage(const AssetImage(UnifyLogoMark.assetPath), context);
      final prof = ref.read(appControllerProvider).snapshot?.profile;
      if (prof != null) {
        CachedStudentAvatar.precachePhoto(
          context,
          photoBase64: prof.photoBase64,
          photoUrl: prof.photoUrl,
        );
      }
    }
  }

  void _bindNotificationHandler() {
    NotificationService.instance.setNotificationRouteHandler((route) {
      if (!mounted) return;
      if (!_bootDismissed || !ref.read(appControllerProvider).hasSession) {
        _pendingNotificationRoute = route;
        return;
      }
      _navigateFromNotification(route);
    });
    unawaited(
      FcmTopicService.instance.initialize(
        prefs: ref.read(appControllerProvider).preferences,
        onRouteTap: (route) {
          if (!mounted) return;
          if (!_bootDismissed || !ref.read(appControllerProvider).hasSession) {
            _pendingNotificationRoute = route;
            return;
          }
          _navigateFromNotification(route);
        },
      ),
    );
  }

  void _bindWidgetDeepLinkHandler() {
    unawaited(
      WidgetSyncService.setDeepLinkHandler((target) {
        if (!mounted) return;
        if (!_bootDismissed || !ref.read(appControllerProvider).hasSession) {
          _pendingWidgetTarget = target;
          return;
        }
        _navigateFromWidget(target);
      }),
    );
  }

  void _navigateFromWidget(WidgetDeepLinkTarget target) {
    final router = ref.read(routerProvider);
    final route = WidgetDeepLink.routeFor(target);
    if (WidgetDeepLink.opensTab(target)) {
      router.go(route);
    } else {
      router.push(route);
    }
    if (target == WidgetDeepLinkTarget.messQr ||
        target == WidgetDeepLinkTarget.messMenu) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final navCtx = ref.read(rootNavigatorKeyProvider).currentContext ?? context;
        if (!navCtx.mounted) return;
        if (target == WidgetDeepLinkTarget.messQr) {
          showMessPassSheet(navCtx);
        } else {
          showWeeklyMessMenuSheet(navCtx);
        }
      });
    }
  }

  void _navigateFromNotification(String route) {
    final router = ref.read(routerProvider);
    final isTab = route == '/home' ||
        route == '/attendance' ||
        route == '/timetable' ||
        route.startsWith('/academics');
    if (isTab) {
      router.go(route);
    } else {
      router.push(route);
    }
  }

  void _runPostBootOnce() {
    if (_postBootStarted) return;
    _postBootStarted = true;
    ref.read(appControllerProvider.notifier).runPostBootTasks();
    _bindNotificationHandler();
    _bindWidgetDeepLinkHandler();
    final pending = _pendingNotificationRoute;
    if (pending != null && ref.read(appControllerProvider).hasSession) {
      _pendingNotificationRoute = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _navigateFromNotification(pending);
      });
    }
    final pendingWidget = _pendingWidgetTarget;
    if (pendingWidget != null && ref.read(appControllerProvider).hasSession) {
      _pendingWidgetTarget = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _navigateFromWidget(pendingWidget);
      });
    }
  }

  void _startBootFade() {
    if (_fading || _bootDismissed) return;
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduced) {
      setState(() => _bootDismissed = true);
      _runPostBootOnce();
      return;
    }
    setState(() => _fading = true);
    _bootFadeCtrl.forward(from: 0.0);
  }

  void _onBootAnimComplete() {
    if (!_minAnimDone.isCompleted) {
      _minAnimDone.complete();
    }
  }

  @override
  void dispose() {
    NotificationService.instance.setNotificationRouteHandler(null);
    FcmTopicService.instance.dispose();
    unawaited(WidgetSyncService.setDeepLinkHandler(null));
    _bootFadeCtrl.dispose();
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

    ref.listen<String>(
      appControllerProvider.select(
        (s) =>
            '${s.snapshot?.profile.photoBase64 ?? ''}|${s.snapshot?.profile.photoUrl ?? ''}',
      ),
      (_, next) {
        final prof = ref.read(appControllerProvider).snapshot?.profile;
        if (prof == null || !mounted) return;
        CachedStudentAvatar.precachePhoto(
          context,
          photoBase64: prof.photoBase64,
          photoUrl: prof.photoUrl,
        );
      },
    );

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

        return Stack(
          fit: StackFit.expand,
          children: [
            // Mount MainShell & DashboardPage underneath as soon as bootstrap finishes
            // so their first layout + raster pass happens behind UnifyBootScreen.
            if (_bootstrapDone) appChild,
            IgnorePointer(
              key: const ValueKey('boot-fade-ignore'),
              ignoring: _fading,
              child: FadeTransition(
                key: const ValueKey('boot-fade-transition'),
                opacity: _bootFadeAnim,
                child: UnifyBootScreen(
                  key: const ValueKey('boot_splash'),
                  onSequenceComplete: _onBootAnimComplete,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
