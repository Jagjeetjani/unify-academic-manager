import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'campus_shared.dart';

class DateSheetPage extends ConsumerWidget {
  const DateSheetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exams =
        ref.watch(appControllerProvider).snapshot?.dateSheet ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Exam Date Sheet'),
        actions: [
          if (exams.isNotEmpty)
            IconButton(
              tooltip: 'Export exams .ics',
              onPressed: () => Share.share(
                IcsExporter.exportDateSheet(exams),
                subject: 'CU Pulse Exam Date Sheet (.ics)',
              ),
              icon: const Icon(Icons.ios_share_rounded),
            ),
        ],
      ),
      body: LazySection(
        section: 'dateSheet',
        child: exams.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  EmptyHint(
                    icon: Icons.event_note_outlined,
                    title: 'No exam schedule yet',
                    subtitle: 'Pull to refresh to check CUIMS date sheet.',
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: exams.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (ctx, i) {
                  final e = exams[i];
                  final dt = DateTime.tryParse(e.date);
                  final now = DateTime.now();
                  final todayDate = DateTime(now.year, now.month, now.day);
                  final daysLeft = dt == null
                      ? null
                      : DateTime(dt.year, dt.month, dt.day)
                          .difference(todayDate)
                          .inDays;
                  return SurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                e.category,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: CuPalette.warning,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                e.subjectName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${e.date} • ${e.timeSlot}',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              Text(
                                'Room ${e.room}${e.seatNo.isNotEmpty ? " • Seat ${e.seatNo}" : ""}',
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
                        if (daysLeft != null && daysLeft >= 0)
                          StatusPill(
                            label: '${daysLeft}d left',
                            color: CuPalette.info,
                          ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
