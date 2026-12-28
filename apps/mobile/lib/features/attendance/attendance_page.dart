import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class AttendancePage extends ConsumerStatefulWidget {
  const AttendancePage({super.key});

  @override
  ConsumerState<AttendancePage> createState() => _AttendancePageState();
}

class _AttendancePageState extends ConsumerState<AttendancePage> {
  String _query = '';
  bool _showHidden = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(icon: Icons.fact_check_outlined, title: 'No data', subtitle: '');
    }

    final target = state.preferences.targetAttendance;
    final hidden = state.preferences.hiddenSubjectCodes;
    final items = snap.attendance.where((s) {
      if (!_showHidden && hidden.contains(s.subjectCode)) return false;
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        return s.subjectName.toLowerCase().contains(q) ||
            s.subjectCode.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    switch (state.preferences.attendanceSort) {
      case 'highest':
        items.sort((a, b) => b.percentage.compareTo(a.percentage));
      case 'alpha':
        items.sort((a, b) => a.subjectName.compareTo(b.subjectName));
      default:
        items.sort((a, b) => a.percentage.compareTo(b.percentage));
    }

    final totalDel = items.fold(0, (s, a) => s + a.delivered);
    final totalEff = items.fold(0, (s, a) => s + a.effectiveAttended);
    final totalPct = totalDel <= 0 ? 100.0 : (totalEff / totalDel) * 100.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance'),
        actions: [
          IconButton(
            onPressed: () => context.push('/predictor'),
            icon: const Icon(Icons.auto_graph_rounded),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'hidden') {
                setState(() => _showHidden = !_showHidden);
              } else {
                ref.read(appControllerProvider.notifier).updatePreferences(
                      state.preferences.copyWith(attendanceSort: v),
                    );
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'lowest', child: Text('Lowest first')),
              const PopupMenuItem(value: 'highest', child: Text('Highest first')),
              const PopupMenuItem(value: 'alpha', child: Text('A–Z')),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'hidden',
                child: Text(_showHidden ? 'Hide muted' : 'Show muted (${hidden.length})'),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(appControllerProvider.notifier).refreshAttendance(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            SurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    totalDel <= 0 ? '—' : '${totalPct.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: totalDel <= 0
                          ? Theme.of(context).colorScheme.onSurfaceVariant
                          : CuPalette.attendanceColor(totalPct, target),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '$totalEff / $totalDel',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  StatusPill(label: '${target.toInt()}%', color: CuPalette.brand),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            ...items.map((s) {
              final hasClasses = s.delivered > 0;
              final c = hasClasses
                  ? CuPalette.attendanceColor(s.percentage, target)
                  : Theme.of(context).colorScheme.onSurfaceVariant;
              final skip = AttendancePredictor.safeToSkip(
                effectiveAttended: s.effectiveAttended,
                delivered: s.delivered,
                targetPercent: target,
              );
              final need = AttendancePredictor.mustAttend(
                effectiveAttended: s.effectiveAttended,
                delivered: s.delivered,
                targetPercent: target,
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SurfaceCard(
                  onTap: () => context.push('/attendance/${s.subjectCode}'),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      MetricRing(
                        valuePercent: hasClasses ? s.percentage : 0,
                        color: c,
                        size: 52,
                        strokeWidth: 5,
                        centerLabel: hasClasses
                            ? '${s.percentage.toStringAsFixed(0)}%'
                            : '—',
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.subjectName,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                SubjectTypeChip(type: s.type),
                                const SizedBox(width: 8),
                                Text(
                                  '${s.effectiveAttended}/${s.delivered}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      StatusPill(
                        label: !hasClasses
                            ? 'No classes'
                            : (s.percentage >= target ? 'Skip $skip' : 'Need $need'),
                        color: c,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: hidden.contains(s.subjectCode) ? 'Unhide subject' : 'Mute subject',
                        onPressed: () => ref
                            .read(appControllerProvider.notifier)
                            .toggleHideSubject(s.subjectCode),
                        icon: Icon(
                          hidden.contains(s.subjectCode)
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 18,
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
      ),
    );
  }
}
