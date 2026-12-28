import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    final theme = Theme.of(context);
    if (snap == null) {
      return const EmptyHint(icon: Icons.school_outlined, title: 'No data', subtitle: '');
    }

    final target = state.preferences.targetAttendance;
    final now = DateTime.now();
    final todayKey = _dayShort[now.weekday - 1];
    final todaySlots = snap.timetable
        .where((s) => s.dayOfWeek == todayKey)
        .toList()
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    final nowMins = now.hour * 60 + now.minute;
    final nextSlot = todaySlots.where((s) => s.endMinutes > nowMins).firstOrNull;
    final visible = snap.attendance
        .where((a) => !state.preferences.hiddenSubjectCodes.contains(a.subjectCode))
        .toList();
    final totalDel = visible.fold(0, (s, a) => s + a.delivered);
    final totalEff = visible.fold(0, (s, a) => s + a.effectiveAttended);
    final hasClasses = totalDel > 0;
    final overallPct = hasClasses ? (totalEff / totalDel) * 100.0 : null;
    final atRisk = visible.where((a) => a.delivered > 0 && a.percentage < target).toList();
    final unread = state.unreadAlertsCount + state.unreadNoticesCount;
    final nextMeal = _nextMeal(state.bundle?.messMenu ?? const [], now);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          snap.profile.name.split(' ').first,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: () => context.push('/notices'),
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text('$unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(
            onPressed: state.isSyncing
                ? null
                : () => ref.read(appControllerProvider.notifier).refreshSnapshot(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(appControllerProvider.notifier).refreshSnapshot(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (state.isDemoMode) ...[
              SurfaceCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                color: CuPalette.info.withValues(alpha: 0.1),
                borderColor: CuPalette.info.withValues(alpha: 0.3),
                onTap: () => context.push('/login'),
                child: const Row(
                  children: [
                    Icon(Icons.science_outlined, size: 16, color: CuPalette.info),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Demo Mode · Sign in to CUIMS',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: CuPalette.info,
                        ),
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios_rounded, size: 13, color: CuPalette.info),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            // Overall Ring + KPI pills
            SurfaceCard(
              padding: const EdgeInsets.all(18),
              onTap: () => context.go('/attendance'),
              child: Row(
                children: [
                  MetricRing(
                    valuePercent: overallPct ?? 0,
                    color: overallPct == null
                        ? theme.colorScheme.onSurfaceVariant
                        : CuPalette.attendanceColor(overallPct, target),
                    size: 84,
                    strokeWidth: 8,
                    centerLabel: overallPct == null
                        ? '—'
                        : '${overallPct.toStringAsFixed(1)}%',
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          !hasClasses
                              ? 'No classes'
                              : (atRisk.isEmpty ? 'On Track' : '${atRisk.length} Short'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: !hasClasses
                                ? theme.colorScheme.onSurfaceVariant
                                : (atRisk.isEmpty ? CuPalette.safe : CuPalette.danger),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            StatusPill(
                              label: 'CGPA ${state.preferences.hideCgpa ? "•••" : (snap.results.isEmpty ? "—" : snap.latestCgpa.toStringAsFixed(2))}',
                              color: CuPalette.info,
                            ),
                            StatusPill(
                              label: '${target.toInt()}% goal',
                              color: CuPalette.brand,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Next Class compact hero
            SurfaceCard(
              padding: const EdgeInsets.all(16),
              onTap: () => context.go('/timetable'),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      nextSlot == null ? Icons.event_available_rounded : Icons.schedule_rounded,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: nextSlot == null
                        ? const Text('Done for today', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nextSlot.subjectName,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${nextSlot.startTime}–${nextSlot.endTime} • ${nextSlot.room}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                  ),
                  if (nextSlot != null)
                    StatusPill(
                      label: nextSlot.startMinutes <= nowMins
                          ? 'NOW'
                          : _fmtDiff(nextSlot.startMinutes - nowMins),
                      color: theme.colorScheme.primary,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 4 Minimal Action Tiles (+ Mess Code tile when hostel is allocated)
            Row(
              children: [
                Expanded(child: _MiniTile(Icons.auto_graph_rounded, 'Predict', CuPalette.info, () => context.push('/predictor'))),
                const SizedBox(width: 8),
                if (snap.hostel?.isAllocated == true)
                  Expanded(child: _MiniTile(Icons.qr_code_2_rounded, 'Mess', CuPalette.warning, () => context.push('/mess-barcode')))
                else
                  Expanded(child: _MiniTile(Icons.badge_outlined, 'ID', CuPalette.brand, () => context.push('/profile'))),
                const SizedBox(width: 8),
                Expanded(child: _MiniTile(Icons.event_note_outlined, 'Exams', CuPalette.warning, () => context.push('/datesheet'))),
                const SizedBox(width: 8),
                Expanded(child: _MiniTile(Icons.task_alt_rounded, 'Tasks', CuPalette.safe, () => context.push('/planner'))),
              ],
            ),

            if (atRisk.isNotEmpty) ...[
              const SizedBox(height: 18),
              ...atRisk.take(3).map((s) {
                final need = AttendancePredictor.mustAttend(
                  effectiveAttended: s.effectiveAttended,
                  delivered: s.delivered,
                  targetPercent: target,
                );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SurfaceCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    onTap: () => context.push('/attendance/${s.subjectCode}'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.subjectName,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusPill(
                          label: '${s.percentage.toStringAsFixed(0)}%  +$need',
                          color: CuPalette.danger,
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],

            if (todaySlots.isNotEmpty) ...[
              SectionHeader(
                title: 'Today',
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                trailing: TextButton(
                  onPressed: () => context.go('/timetable'),
                  child: const Text('Week'),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < todaySlots.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        SizedBox(
                          width: 176,
                          child: SurfaceCard(
                            padding: const EdgeInsets.all(12),
                            onTap: () => context.go('/timetable'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Text(todaySlots[i].startTime, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                    const Spacer(),
                                    SubjectTypeChip(type: todaySlots[i].sessionType),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  todaySlots[i].subjectName,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  todaySlots[i].room,
                                  style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],

            if (nextMeal != null) ...[
              const SizedBox(height: 14),
              SurfaceCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () => context.push('/hostel'),
                child: Row(
                  children: [
                    const Icon(Icons.restaurant_menu_rounded, color: CuPalette.warning, size: 18),
                    const SizedBox(width: 10),
                    Text(nextMeal.$1, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        nextMeal.$2,
                        style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _fmtDiff(int m) => m < 60 ? '${m}m' : '${m ~/ 60}h ${m % 60}m';

  static (String, String)? _nextMeal(List<DayMessMenu> menu, DateTime now) {
    if (menu.isEmpty) return null;
    final day = menu.where((m) => m.dayOfWeek == _dayShort[now.weekday - 1]).firstOrNull ?? menu.first;
    final mins = now.hour * 60 + now.minute;
    if (mins < 570) return ('Breakfast', day.breakfast);
    if (mins < 870) return ('Lunch', day.lunch);
    if (mins < 1095) return ('Snacks', day.snacks);
    return ('Dinner', day.dinner);
  }
}

class _MiniTile extends StatelessWidget {
  const _MiniTile(this.icon, this.label, this.color, this.onTap);
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SurfaceCard(
        padding: const EdgeInsets.symmetric(vertical: 12),
        onTap: onTap,
        child: Column(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 5),
            Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ],
        ),
      );
}
