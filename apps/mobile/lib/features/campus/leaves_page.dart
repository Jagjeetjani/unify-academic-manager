import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'campus_shared.dart';

class LeavesPage extends ConsumerWidget {
  const LeavesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final leaves = state.snapshot?.leaves ?? const [];
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Leaves Tracker'),
        actions: [
          TextButton.icon(
            onPressed: state.isSyncing
                ? null
                : () => ref
                    .read(appControllerProvider.notifier)
                    .refreshDutyLeaves(),
            icon: const Icon(Icons.sync_rounded, size: 16),
            label: const Text('Duty Leave'),
          ),
        ],
      ),
      body: LazySection(
        section: 'leaves',
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Apply on CUIMS',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: () => openCampusExternal(
                          context,
                          '${bundle.baseUrl}${bundle.endpoint("dutyLeave", "/frmStudentApplyDutyLeave.aspx")}',
                        ),
                        child: const Text('Duty Leave'),
                      ),
                      FilledButton.tonal(
                        onPressed: () => openCampusExternal(
                          context,
                          '${bundle.baseUrl}${bundle.endpoint("hostelLeave", "/frmStudentHostelLeave.aspx")}',
                        ),
                        child: const Text('Hostel Leave'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SectionHeader(title: 'Application History'),
            if (leaves.isEmpty)
              const SurfaceCard(child: Text('No leave applications found.'))
            else
              ...leaves.map((l) {
                final col = l.status == 'Approved'
                    ? CuPalette.safe
                    : (l.status == 'Rejected'
                        ? CuPalette.danger
                        : CuPalette.warning);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l.type,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '${l.fromDate} → ${l.toDate}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              Text(
                                l.reason,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        StatusPill(label: l.status, color: col),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
