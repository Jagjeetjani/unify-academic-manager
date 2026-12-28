import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';

class TimetablePage extends ConsumerStatefulWidget {
  const TimetablePage({super.key});

  @override
  ConsumerState<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends ConsumerState<TimetablePage> {
  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  late String _selectedDay;
  bool _weekMode = false;

  @override
  void initState() {
    super.initState();
    _selectedDay = _days[DateTime.now().weekday - 1];
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(
        icon: Icons.calendar_view_day_outlined,
        title: 'No timetable loaded',
        subtitle: 'Sync with CUIMS to view your weekly schedule.',
      );
    }

    final daySlots = snap.timetable
        .where((s) => s.dayOfWeek == _selectedDay)
        .toList()
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Timetable'),
        actions: [
          IconButton(
            tooltip: _weekMode ? 'Day view' : 'Week overview',
            onPressed: () => setState(() => _weekMode = !_weekMode),
            icon: Icon(_weekMode ? Icons.view_day_outlined : Icons.calendar_view_week_rounded),
          ),
          IconButton(
            tooltip: 'Export .ics calendar',
            onPressed: () async {
              final ics = IcsExporter.exportTimetable(snap.timetable);
              await Share.share(ics, subject: 'CU Pulse Timetable (.ics)');
            },
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!_weekMode)
            SizedBox(
              height: 52,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                scrollDirection: Axis.horizontal,
                itemCount: _days.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final d = _days[i];
                  final selected = d == _selectedDay;
                  final count = snap.timetable.where((s) => s.dayOfWeek == d).length;
                  return ChoiceChip(
                    showCheckmark: false,
                    label: Text('$d ($count)'),
                    selected: selected,
                    onSelected: (_) => setState(() => _selectedDay = d),
                  );
                },
              ),
            ),
          Expanded(
            child: _weekMode
                ? _buildWeekOverview(snap.timetable)
                : _buildDaySchedule(daySlots),
          ),
        ],
      ),
    );
  }

  Widget _buildDaySchedule(List<TimetableSlot> slots) {
    if (slots.isEmpty) {
      return EmptyHint(
        icon: Icons.weekend_outlined,
        title: 'No classes on $_selectedDay',
        subtitle: 'Free day',
      );
    }
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
      itemCount: slots.length,
      itemBuilder: (ctx, i) {
        final s = slots[i];
        final prev = i > 0 ? slots[i - 1] : null;
        final freeGap = prev != null ? s.startMinutes - prev.endMinutes : 0;
        final color = CuPalette.sessionTypeColor(s.sessionType, dark: CuPalette.isDark(context));

        return Column(
          children: [
            if (freeGap >= 30)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: StatusPill(
                        label: 'Free slot • ${freeGap}m',
                        color: CuPalette.safe,
                        icon: Icons.coffee_outlined,
                      ),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SurfaceCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    SizedBox(
                      width: 64,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.startTime,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            s.endTime,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: 4,
                      height: 52,
                      margin: const EdgeInsets.only(right: 12),
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SubjectTypeChip(type: s.sessionType),
                              const SizedBox(width: 6),
                              if (s.subjectCode.isNotEmpty)
                                Text(
                                  s.subjectCode,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            s.subjectName,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Room ${s.room.isEmpty ? "TBA" : s.room}'
                            '${s.teacherName.isNotEmpty ? " • ${s.teacherName}" : ""}'
                            '${s.group.isNotEmpty ? " • ${s.group}" : ""}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildWeekOverview(List<TimetableSlot> all) {
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
      children: _days.map((d) {
        final slots = all.where((s) => s.dayOfWeek == d).toList()
          ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SurfaceCard(
            padding: const EdgeInsets.all(14),
            onTap: () => setState(() {
              _selectedDay = d;
              _weekMode = false;
            }),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(d, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    const Spacer(),
                    StatusPill(
                      label: slots.isEmpty ? 'Free' : '${slots.length} classes',
                      color: slots.isEmpty ? CuPalette.safe : CuPalette.info,
                    ),
                  ],
                ),
                if (slots.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: slots
                        .map((s) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                              decoration: BoxDecoration(
                                color: CuPalette.sessionTypeColor(s.sessionType)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${s.startTime} ${s.subjectName.split(" ").first} (${s.room})',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                              ),
                            ))
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
