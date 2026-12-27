import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class MoreHubPage extends ConsumerWidget {
  const MoreHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final unread = state.unreadAlertsCount + state.unreadNoticesCount;

    final items = [
      (Icons.auto_graph_rounded, 'Predictor', CuPalette.info, '/predictor', 0),
      (Icons.event_note_outlined, 'Date Sheet', CuPalette.warning, '/datesheet', 0),
      (Icons.menu_book_rounded, 'Courses', CuPalette.lab, '/courses', 0),
      (Icons.task_alt_rounded, 'Tasks', CuPalette.safe, '/planner', state.pendingTasksCount),
      (Icons.badge_outlined, 'ID & Mentor', CuPalette.brand, '/profile', 0),
      (Icons.receipt_long_outlined, 'Fees', CuPalette.safe, '/fees', 0),
      (Icons.restaurant_menu_rounded, 'Hostel & Mess', CuPalette.warning, '/hostel', 0),
      (Icons.qr_code_2_rounded, 'Mess Code', CuPalette.warning, '/mess-barcode', 0),
      (Icons.time_to_leave_outlined, 'Leaves', CuPalette.tutorial, '/leaves', 0),
      (Icons.notifications_outlined, 'Notices', CuPalette.danger, '/notices', unread),
      (Icons.public_rounded, 'MOOCs & SWC', CuPalette.info, '/moocs', 0),
      (Icons.tune_rounded, 'Settings', Theme.of(context).colorScheme.primary, '/settings', 0),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.55,
        ),
        itemCount: items.length,
        itemBuilder: (ctx, i) {
          final (icon, label, color, route, badge) = items[i];
          return SurfaceCard(
            onTap: () => context.push(route),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(icon, color: color, size: 24),
                    const Spacer(),
                    if (badge > 0) StatusPill(label: '$badge', color: color),
                  ],
                ),
                Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ],
            ),
          );
        },
      ),
    );
  }
}
