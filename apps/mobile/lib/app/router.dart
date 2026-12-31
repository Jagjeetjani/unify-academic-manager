import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/state/app_controller.dart';
import '../features/academics/academics_page.dart';
import '../features/attendance/attendance_page.dart';
import '../features/attendance/subject_detail_page.dart';
import '../features/calendar/academic_calendar_page.dart';
import '../features/campus/courses_page.dart';
import '../features/campus/datesheet_page.dart';
import '../features/campus/fees_page.dart';
import '../features/campus/hostel_mess_page.dart';
import '../features/campus/leaves_page.dart';
import '../features/campus/mess_barcode_page.dart';
import '../features/campus/moocs_swc_page.dart';
import '../features/campus/more_hub_page.dart';
import '../features/campus/notices_page.dart';
import '../features/campus/profile_id_card_page.dart';
import '../features/contacts/campus_contacts_page.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/duo/duo_page.dart';
import '../features/onboarding/login_page.dart';
import '../features/planner/planner_page.dart';
import '../features/predictor/predictor_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shell/main_shell.dart';
import '../features/timetable/timetable_page.dart';

final rootNavigatorKeyProvider = Provider<GlobalKey<NavigatorState>>(
  (ref) => GlobalKey<NavigatorState>(),
);

final routerProvider = Provider<GoRouter>((ref) {
  final navKey = ref.watch(rootNavigatorKeyProvider);
  final hasSession = ref.watch(appControllerProvider.select((s) => s.hasSession));
  final isFirstLoginSync = ref.watch(
    appControllerProvider.select((s) => s.isFirstLoginSync),
  );
  final isInit = ref.watch(appControllerProvider.select((s) => s.isInitialized));

  return GoRouter(
    navigatorKey: navKey,
    initialLocation: hasSession && !isFirstLoginSync ? '/home' : '/login',
    redirect: (context, state) {
      if (!isInit) return null;
      final loc = state.matchedLocation;
      if (isFirstLoginSync) return loc == '/login' ? null : '/login';
      if (loc == '/onboarding' || loc == '/welcome') {
        return hasSession ? '/home' : '/login';
      }
      final isAuthRoute = loc == '/login';
      if (!hasSession && !isAuthRoute) return '/login';
      if (hasSession && loc == '/login') return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/onboarding', redirect: (_, __) => '/login'),
      GoRoute(path: '/welcome', redirect: (_, __) => '/login'),
      GoRoute(path: '/login', builder: (_, __) => const LoginPage()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MainShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/home', builder: (_, __) => const DashboardPage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/attendance', builder: (_, __) => const AttendancePage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/timetable', builder: (_, __) => const TimetablePage()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/academics',
              builder: (_, st) => AcademicsPage(
                initialTab: st.uri.queryParameters['tab'],
                tabRequestId: st.uri.queryParameters['t'],
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/more', builder: (_, __) => const MoreHubPage()),
          ]),
        ],
      ),
      GoRoute(
        path: '/attendance/:code',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: SubjectDetailPage(subjectCode: st.pathParameters['code'] ?? ''),
        ),
      ),
      GoRoute(
        path: '/predictor',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const PredictorPage(),
        ),
      ),
      GoRoute(
        path: '/datesheet',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const DateSheetPage(),
        ),
      ),
      GoRoute(
        path: '/calendar',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const AcademicCalendarPage(),
        ),
      ),
      GoRoute(
        path: '/duo',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const DuoPage(),
        ),
      ),
      GoRoute(
        path: '/courses',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const CoursesPage(),
        ),
      ),
      GoRoute(
        path: '/fees',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const FeesPage(),
        ),
      ),
      GoRoute(
        path: '/hostel',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const HostelMessPage(),
        ),
      ),
      GoRoute(
        path: '/mess-barcode',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const MessBarcodePage(),
        ),
      ),
      GoRoute(
        path: '/profile',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const ProfileIdCardPage(),
        ),
      ),
      GoRoute(
        path: '/notices',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const NoticesPage(),
        ),
      ),
      GoRoute(
        path: '/leaves',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const LeavesPage(),
        ),
      ),
      GoRoute(
        path: '/moocs',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const MoocsSwcPage(),
        ),
      ),
      GoRoute(
        path: '/contacts',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const CampusContactsPage(),
        ),
      ),
      GoRoute(
        path: '/planner',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const PlannerPage(),
        ),
      ),
      GoRoute(
        path: '/settings',
        pageBuilder: (_, st) => CupertinoPage<void>(
          key: st.pageKey,
          child: const SettingsPage(),
        ),
      ),
    ],
    errorBuilder: (_, st) => Scaffold(
      body: Center(child: Text('Route not found: ${st.uri}')),
    ),
  );
});
