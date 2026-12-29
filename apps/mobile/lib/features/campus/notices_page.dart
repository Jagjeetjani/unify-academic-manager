import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

/// Formats ISO dates (`YYYY-MM-DD`, `YYYY-MM-DDTHH:mm...`) or `d MMM yyyy`
/// into friendly labels: `Today`, `Yesterday`, or `29 Dec`.
String formatFriendlyNoticeDate(String raw, {DateTime? now}) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  DateTime? parsed = DateTime.tryParse(clean);
  if (parsed == null) {
    final dateOnly = clean.split('T').first.trim();
    parsed = DateTime.tryParse(dateOnly);
  }
  if (parsed == null) {
    for (final fmt in const ['d MMM yyyy', 'dd MMM yyyy', 'dd-MM-yyyy', 'dd/MM/yyyy']) {
      try {
        parsed = DateFormat(fmt).parseStrict(clean);
        break;
      } catch (_) {}
    }
  }
  if (parsed == null) return clean;
  final day = DateTime(parsed.year, parsed.month, parsed.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return DateFormat('d MMM').format(day);
}

/// Normalizes legacy persisted `"N component(s) available."` alert bodies.
String formatNoticeAlertBody(String raw) {
  final m = RegExp(r'^(\d+)\s+component\(s\)\s+available\.?$', caseSensitive: false)
      .firstMatch(raw.trim());
  if (m != null) {
    final count = int.tryParse(m.group(1)!) ?? 0;
    return count == 1 ? '1 assessment available' : '$count assessments available';
  }
  return raw;
}

class NoticesPage extends ConsumerWidget {
  const NoticesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final notices = state.snapshot?.notices ?? const [];
    final alerts = state.alerts;
    final isDark = CuPalette.isDark(context);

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
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          const SectionHeader(
            title: 'Updates',
            padding: EdgeInsets.fromLTRB(4, 4, 4, 10),
          ),
          if (alerts.isEmpty)
            const SurfaceCard(child: Text('No new updates'))
          else
            ...alerts.map((a) {
              final unread = !a.isRead;
              final accent = CuPalette.blue(context);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  color: unread
                      ? accent.withValues(alpha: isDark ? 0.12 : 0.05)
                      : null,
                  borderColor: unread ? accent.withValues(alpha: 0.45) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (unread) ...[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          StatusPill(
                            label: a.category,
                            color: unread
                                ? accent
                                : CuPalette.secondaryLabel(context),
                          ),
                          const Spacer(),
                          Text(
                            formatFriendlyNoticeDate(a.createdAtIso),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight:
                                  unread ? FontWeight.w600 : FontWeight.w400,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        a.title,
                        style: TextStyle(
                          fontWeight:
                              unread ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        formatNoticeAlertBody(a.body),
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
          const SectionHeader(title: 'CUIMS Notices & Library'),
          if (notices.isEmpty)
            const SurfaceCard(child: Text('No portal notices available.'))
          else
            ...notices.map((n) {
              final unread = !state.readNoticeIds.contains(n.id);
              final col = n.category == 'Important'
                  ? CuPalette.danger
                  : (n.category == 'Library'
                      ? CuPalette.warning
                      : CuPalette.info);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  color: unread
                      ? col.withValues(alpha: isDark ? 0.12 : 0.05)
                      : null,
                  borderColor: unread ? col.withValues(alpha: 0.45) : null,
                  onTap: () => ref
                      .read(appControllerProvider.notifier)
                      .markNoticeRead(n.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (unread) ...[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: col,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          StatusPill(label: n.category, color: col),
                          const Spacer(),
                          Text(
                            formatFriendlyNoticeDate(n.date),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight:
                                  unread ? FontWeight.w600 : FontWeight.w400,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        n.title,
                        style: TextStyle(
                          fontWeight:
                              unread ? FontWeight.w700 : FontWeight.w600,
                        ),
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
