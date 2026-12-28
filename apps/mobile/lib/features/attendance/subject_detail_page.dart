import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class SubjectDetailPage extends ConsumerStatefulWidget {
  const SubjectDetailPage({super.key, required this.subjectCode});
  final String subjectCode;

  @override
  ConsumerState<SubjectDetailPage> createState() => _SubjectDetailPageState();
}

class _SubjectDetailPageState extends ConsumerState<SubjectDetailPage> {
  int _extraAttend = 0;
  int _extraSkip = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref
          .read(appControllerProvider.notifier)
          .loadSubjectLectures(widget.subjectCode),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    final subject = snap?.attendance
        .where((a) => a.subjectCode == widget.subjectCode)
        .firstOrNull;
    if (snap == null || subject == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Subject Report')),
        body: const EmptyHint(
          icon: Icons.error_outline,
          title: 'Subject not found',
          subtitle: 'Try refreshing your CUIMS attendance.',
        ),
      );
    }

    final target = state.preferences.targetAttendance;
    final lectures = snap.lectures
        .where((l) => l.subjectCode == subject.subjectCode)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final sim = AttendancePredictor.simulate(
      subject: subject,
      timetable: snap.timetable,
      targetPercent: target,
      extraAttend: _extraAttend,
      extraSkip: _extraSkip,
      holidayDates: state.bundle?.academicCalendar.holidayDateSet ?? const {},
    );
    final c = CuPalette.attendanceColor(sim.projectedPercentage, target);

    return Scaffold(
      appBar: AppBar(
        title: Text(subject.subjectCode),
        actions: [
          IconButton(
            tooltip: state.preferences.hiddenSubjectCodes.contains(subject.subjectCode)
                ? 'Unhide subject'
                : 'Mute subject',
            onPressed: () => ref
                .read(appControllerProvider.notifier)
                .toggleHideSubject(subject.subjectCode),
            icon: Icon(
              state.preferences.hiddenSubjectCodes.contains(subject.subjectCode)
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
          IconButton(
            tooltip: 'Export PDF Report',
            onPressed: () => PdfExportService.shareSubjectReport(
              profile: snap.profile,
              subject: subject,
              lectures: lectures,
              targetPercent: target,
            ),
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SubjectTypeChip(type: subject.type),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        subject.subjectName,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                if (subject.teacherName.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subject.teacherName,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    MetricRing(
                      valuePercent: subject.percentage,
                      color: CuPalette.attendanceColor(subject.percentage, target),
                      size: 82,
                      strokeWidth: 8,
                      centerLabel: '${subject.percentage.toStringAsFixed(1)}%',
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 10,
                        children: [
                          _Kv('Delivered', '${subject.delivered}'),
                          _Kv('Attended', '${subject.attended}'),
                          _Kv('Duty Leave', '${subject.dutyLeave}'),
                          _Kv('Medical Leave', '${subject.medicalLeave}'),
                          _Kv('Absent', '${subject.absent}'),
                          _Kv('Credits', subject.credits.toStringAsFixed(1)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Quick Inline What-If Simulator
          const SectionHeader(title: 'Quick What-If Simulator'),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Projected Attendance', style: TextStyle(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    StatusPill(
                      label: '${sim.projectedPercentage.toStringAsFixed(1)}%',
                      color: c,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _StepperRow(
                  label: 'Attend next',
                  value: _extraAttend,
                  color: CuPalette.safe,
                  onChanged: (v) => setState(() => _extraAttend = v),
                ),
                const SizedBox(height: 8),
                _StepperRow(
                  label: 'Skip next',
                  value: _extraSkip,
                  color: CuPalette.danger,
                  onChanged: (v) => setState(() => _extraSkip = v),
                ),
                if (sim.estimatedTargetDate != null && !sim.isSafe) ...[
                  const SizedBox(height: 10),
                  Text(
                    'If you attend every scheduled class (excluding CU holidays), '
                    'you reach ${target.toInt()}% around '
                    '${sim.estimatedTargetDate!.day}/${sim.estimatedTargetDate!.month}/${sim.estimatedTargetDate!.year}.',
                    style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),

          // Dot Timeline Matrix
          if (lectures.isNotEmpty) ...[
            const SectionHeader(title: 'Lecture Timeline Dots'),
            SurfaceCard(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: lectures.reversed.map((l) {
                  final color = switch (l.status) {
                    LectureStatus.present => CuPalette.safe,
                    LectureStatus.dutyLeave => CuPalette.info,
                    LectureStatus.medicalLeave => CuPalette.warning,
                    LectureStatus.holiday => Colors.grey,
                    LectureStatus.absent => CuPalette.danger,
                  };
                  final ch = switch (l.status) {
                    LectureStatus.present => 'P',
                    LectureStatus.dutyLeave => 'D',
                    LectureStatus.medicalLeave => 'M',
                    LectureStatus.holiday => 'H',
                    LectureStatus.absent => 'A',
                  };
                  return Tooltip(
                    message: '${l.date} (${l.status.name})',
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: color.withValues(alpha: 0.5)),
                      ),
                      child: Center(
                        child: Text(
                          ch,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            // Full Chronological Lecture History
            const SectionHeader(title: 'Full Attendance Report'),
            ...lectures.map((l) {
              final color = switch (l.status) {
                LectureStatus.present => CuPalette.safe,
                LectureStatus.dutyLeave => CuPalette.info,
                LectureStatus.medicalLeave => CuPalette.warning,
                LectureStatus.holiday => Colors.grey,
                LectureStatus.absent => CuPalette.danger,
              };
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SurfaceCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${l.date} • ${l.timeSlot}',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                            if (l.topic.isNotEmpty)
                              Text(
                                '${l.topic} • Room ${l.room}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      StatusPill(label: l.status.name.toUpperCase(), color: color),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _Kv extends StatelessWidget {
  const _Kv(this.k, this.v);
  final String k;
  final String v;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 96,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(k, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
            Text(
              v,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.value,
    required this.color,
    required this.onChanged,
  });

  final String label;
  final int value;
  final Color color;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const Spacer(),
          IconButton.outlined(
            visualDensity: VisualDensity.compact,
            onPressed: value > 0 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove, size: 16),
          ),
          SizedBox(
            width: 34,
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w800, color: color, fontSize: 15),
            ),
          ),
          IconButton.outlined(
            visualDensity: VisualDensity.compact,
            onPressed: value < 40 ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add, size: 16),
          ),
        ],
      );
}
