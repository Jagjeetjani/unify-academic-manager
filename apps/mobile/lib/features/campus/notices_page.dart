import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class NoticesPage extends ConsumerWidget {
  const NoticesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final notices = state.snapshot?.notices ?? const [];
    final alerts = state.alerts;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notices & Updates'),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(appControllerProvider.notifier).markAllAlertsRead();
              for (final n in notices) {
                ref.read(appControllerProvider.notifier).markNoticeRead(n.id);
              }
            },
            child: const Text('Mark read'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader(
            title: 'Updates',
            padding: EdgeInsets.fromLTRB(4, 4, 4, 10),
          ),
          if (alerts.isEmpty)
            const SurfaceCard(child: Text('No new updates'))
          else
            ...alerts.map((a) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SurfaceCard(
                    padding: const EdgeInsets.all(14),
                    borderColor: a.isRead ? null : CuPalette.brand,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            StatusPill(
                              label: a.category,
                              color: a.isRead ? Colors.grey : CuPalette.brand,
                            ),
                            const Spacer(),
                            Text(
                              a.createdAtIso.split('T').first,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          a.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(a.body, style: const TextStyle(fontSize: 12.5)),
                      ],
                    ),
                  ),
                )),
          const SectionHeader(title: 'CUIMS Notices & Library'),
          if (notices.isEmpty)
            const SurfaceCard(child: Text('No portal notices available.'))
          else
            ...notices.map((n) {
              final read = state.readNoticeIds.contains(n.id);
              final col = n.category == 'Important'
                  ? CuPalette.danger
                  : (n.category == 'Library'
                      ? CuPalette.warning
                      : CuPalette.info);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  borderColor: read ? null : col.withValues(alpha: 0.45),
                  onTap: () => ref
                      .read(appControllerProvider.notifier)
                      .markNoticeRead(n.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          StatusPill(label: n.category, color: col),
                          const Spacer(),
                          Text(n.date, style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        n.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        n.body,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
