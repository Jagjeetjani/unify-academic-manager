import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/state/app_controller.dart';
import '../features/academics/academics_page.dart';
import '../features/attendance/attendance_page.dart';
import '../features/attendance/subject_detail_page.dart';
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
import '../features/dashboard/dashboard_page.dart';
import '../features/onboarding/login_page.dart';
import '../features/planner/planner_page.dart';
import '../features/predictor/predictor_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shell/main_shell.dart';
import '../features/timetable/timetable_page.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final hasSession = ref.watch(appControllerProvider.select((s) => s.hasSession));
  final isDemoMode = ref.watch(appControllerProvider.select((s) => s.isDemoMode));
  final isInit = ref.watch(appControllerProvider.select((s) => s.isInitialized));

  return GoRouter(
    initialLocation: hasSession ? '/home' : '/login',
    redirect: (context, state) {
      if (!isInit) return null;
      final loc = state.matchedLocation;
      if (loc == '/onboarding' || loc == '/welcome') {
        return hasSession ? '/home' : '/login';
      }
      final isAuthRoute = loc == '/login';
      if (!hasSession && !isAuthRoute) return '/login';
      if (hasSession && !isDemoMode && loc == '/login') return '/home';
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
        builder: (_, st) => SubjectDetailPage(subjectCode: st.pathParameters['code'] ?? ''),
      ),
      GoRoute(path: '/predictor', builder: (_, __) => const PredictorPage()),
      GoRoute(path: '/datesheet', builder: (_, __) => const DateSheetPage()),
      GoRoute(path: '/courses', builder: (_, __) => const CoursesPage()),
      GoRoute(path: '/fees', builder: (_, __) => const FeesPage()),
      GoRoute(path: '/hostel', builder: (_, __) => const HostelMessPage()),
      GoRoute(path: '/mess-barcode', builder: (_, __) => const MessBarcodePage()),
      GoRoute(path: '/profile', builder: (_, __) => const ProfileIdCardPage()),
      GoRoute(path: '/notices', builder: (_, __) => const NoticesPage()),
      GoRoute(path: '/leaves', builder: (_, __) => const LeavesPage()),
      GoRoute(path: '/moocs', builder: (_, __) => const MoocsSwcPage()),
      GoRoute(path: '/planner', builder: (_, __) => const PlannerPage()),
      GoRoute(path: '/settings', builder: (_, __) => const SettingsPage()),
    ],
    errorBuilder: (_, st) => Scaffold(
      body: Center(child: Text('Route not found: ${st.uri}')),
    ),
  );
});
