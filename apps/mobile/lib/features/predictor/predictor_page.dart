import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class PredictorPage extends ConsumerStatefulWidget {
  const PredictorPage({super.key});

  @override
  ConsumerState<PredictorPage> createState() => _PredictorPageState();
}

class _PredictorPageState extends ConsumerState<PredictorPage> {
  int _horizonDays = 14;
  int _attendPctSlider = 100; // simulate attending X% of scheduled classes

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Bunk Predictor')),
        body: const EmptyHint(
          icon: Icons.auto_graph_rounded,
          title: 'Sync attendance first',
          subtitle: 'Attendance & timetable are needed to forecast accurately.',
        ),
      );
    }

    final target = state.preferences.targetAttendance;
    final holidays = state.bundle?.academicCalendar.holidayDateSet ?? const {};
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final advice = AttendancePredictor.evaluateDate(
      targetDate: tomorrow,
      subjects: snap.attendance,
      timetable: snap.timetable,
      targetPercent: target,
      holidayDates: holidays,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Smart Bunk Predictor')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // One-tap "Can I skip tomorrow?" card
          SurfaceCard(
            color: (advice.safeToSkipAll ? CuPalette.safe : CuPalette.danger)
                .withValues(alpha: 0.09),
            borderColor: (advice.safeToSkipAll ? CuPalette.safe : CuPalette.danger)
                .withValues(alpha: 0.35),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      advice.safeToSkipAll
                          ? Icons.verified_rounded
                          : Icons.warning_rounded,
                      color: advice.safeToSkipAll ? CuPalette.safe : CuPalette.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        advice.perSubject.isEmpty
                            ? 'Tomorrow (${DateFormat('EEE, d MMM').format(tomorrow)}) has no scheduled classes!'
                            : advice.safeToSkipAll
                                ? 'Safe to skip tomorrow (${DateFormat('EEE').format(tomorrow)})'
                                : 'Skipping tomorrow drops you below ${target.toInt()}%',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                    ),
                  ],
                ),
                if (advice.perSubject.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ...advice.perSubject.map((imp) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${imp.subjectName} (${imp.classesTomorrow}x)',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              '${imp.currentPct.toStringAsFixed(1)}% → ${imp.afterSkipPct.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: imp.safeToSkip ? CuPalette.safe : CuPalette.danger,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      )),
                ],
              ],
            ),
          ),

          // Controls
          const SectionHeader(title: 'Forecast Controls (Timetable + CU Holidays)'),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Target Attendance', style: TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    StatusPill(label: '${target.toInt()}%', color: CuPalette.brand),
                  ],
                ),
                Slider(
                  value: target.clamp(60, 95),
                  min: 60,
                  max: 95,
                  divisions: 7,
                  label: '${target.toInt()}%',
                  onChanged: (v) => ref.read(appControllerProvider.notifier).updatePreferences(
                        state.preferences.copyWith(targetAttendance: v),
                      ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Text('Forecast Horizon', style: TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text('Next $_horizonDays days', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                Slider(
                  value: _horizonDays.toDouble(),
                  min: 7,
                  max: 45,
                  divisions: 38,
                  onChanged: (v) => setState(() => _horizonDays = v.round()),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Text('Planned Attendance Rate', style: TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text('$_attendPctSlider%', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                Slider(
                  value: _attendPctSlider.toDouble(),
                  min: 0,
                  max: 100,
                  divisions: 20,
                  onChanged: (v) => setState(() => _attendPctSlider = v.round()),
                ),
                Text(
                  'Skips ${holidays.length} holidays',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          const SectionHeader(title: 'Subject-by-Subject Forecast'),
          ...snap.attendance.map((s) {
            final planned = AttendancePredictor.countScheduledClasses(
              subjectCode: s.subjectCode,
              timetable: snap.timetable,
              fromDate: DateTime.now(),
              days: _horizonDays,
              holidayDates: holidays,
            );
            final simAttend = ((planned * _attendPctSlider) / 100.0).round();
            final simSkip = (planned - simAttend).clamp(0, planned);
            final sim = AttendancePredictor.simulate(
              subject: s,
              timetable: snap.timetable,
              targetPercent: target,
              extraAttend: simAttend,
              extraSkip: simSkip,
              horizonDays: _horizonDays,
              holidayDates: holidays,
            );
            final projColor = CuPalette.attendanceColor(sim.projectedPercentage, target);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SurfaceCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.subjectName,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                          ),
                        ),
                        StatusPill(
                          label: '${s.percentage.toStringAsFixed(1)}% → ${sim.projectedPercentage.toStringAsFixed(1)}%',
                          color: projColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$planned class(es) in next $_horizonDays days (attend $simAttend, skip $simSkip)',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (sim.mustAttendCount > 0 && sim.estimatedTargetDate != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Full recovery date: ${DateFormat('EEE, d MMM yyyy').format(sim.estimatedTargetDate!)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: CuPalette.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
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
