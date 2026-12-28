import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'widgets/goal_picker_sheet.dart';
import 'widgets/subject_history_tab.dart';
import 'widgets/subject_plan_tab.dart';
import 'widgets/subject_simulator_tab.dart';

enum _DetailTab { simulator, history, plan }

class SubjectDetailPage extends ConsumerStatefulWidget {
  const SubjectDetailPage({super.key, required this.subjectCode});
  final String subjectCode;

  @override
  ConsumerState<SubjectDetailPage> createState() => _SubjectDetailPageState();
}

class _SubjectDetailPageState extends ConsumerState<SubjectDetailPage> {
  _DetailTab _tab = _DetailTab.simulator;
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

  void _setSubjectGoal(AppPreferences prefs, int? goal) {
    final next = Map<String, int>.from(prefs.subjectGoals);
    final key = normalizeSubjectGoalKey(widget.subjectCode);
    if (goal == null) {
      next.remove(key);
    } else {
      next[key] = goal.clamp(60, 95);
    }
    ref
        .read(appControllerProvider.notifier)
        .updatePreferences(prefs.copyWith(subjectGoals: next));
  }

  CourseInfo? _matchCourse(
    SubjectAttendance subject,
    List<CourseInfo> courses,
  ) {
    final code = subject.subjectCode.trim().toLowerCase();
    if (code.isNotEmpty) {
      final hit = courses
          .where((c) => c.courseCode.trim().toLowerCase() == code)
          .firstOrNull;
      if (hit != null) return hit;
    }
    final name = subject.subjectName.trim().toLowerCase();
    return courses
        .where((c) => c.courseName.trim().toLowerCase() == name)
        .firstOrNull;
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
        appBar: AppBar(title: const Text('Subject')),
        body: const EmptyHint(
          icon: Icons.error_outline,
          title: 'Subject not found',
          subtitle: 'Try refreshing your CUIMS attendance.',
        ),
      );
    }

    final prefs = state.preferences;
    final globalGoal = prefs.targetAttendance.round().clamp(60, 95);
    final goalOverride =
        prefs.subjectGoals[normalizeSubjectGoalKey(subject.subjectCode)];
    final effectiveGoal = effectiveGoalForSubject(prefs, subject.subjectCode);
    final goalDouble = effectiveGoal.toDouble();
    final isCustomGoal = goalOverride != null;
    final isMuted = prefs.hiddenSubjectCodes.contains(subject.subjectCode);
    final hideValues = prefs.hideCgpa;
    final hasClasses = subject.delivered > 0;
    final course = _matchCourse(subject, snap.courses);
    final lectures = snap.lectures
        .where((l) => l.subjectCode == subject.subjectCode)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final skip = AttendancePredictor.safeToSkip(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goalDouble,
    );
    final need = AttendancePredictor.mustAttend(
      effectiveAttended: subject.effectiveAttended,
      delivered: subject.delivered,
      targetPercent: goalDouble,
    );

    final Color statusColor;
    final String statusLabel;
    if (!hasClasses) {
      statusColor = CuPalette.secondaryLabel(context);
      statusLabel = 'No classes';
    } else if (subject.percentage < goalDouble) {
      statusColor = CuPalette.red(context);
      statusLabel = 'Need $need';
    } else if (skip == 0) {
      statusColor = CuPalette.orange(context);
      statusLabel = 'At goal';
    } else {
      statusColor = CuPalette.green(context);
      statusLabel = 'Skip $skip';
    }

    final typeLabel = switch (subject.type.toUpperCase()) {
      'P' => 'LAB',
      'T' => 'TUT',
      _ => 'LEC',
    };
    final subtitle = [
      subject.subjectCode.trim(),
      typeLabel,
      if (course != null && course.section.trim().isNotEmpty)
        course.section.trim(),
    ].where((p) => p.isNotEmpty).join(' · ');

    void openGoalPicker() => showSubjectGoalPickerSheet(
          context,
          subjectName: subject.subjectName,
          globalGoal: globalGoal,
          currentOverride: goalOverride,
          onSelected: (g) => _setSubjectGoal(prefs, g),
        );

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 136,
        leading: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: CuPalette.blue(context),
            padding: const EdgeInsets.only(left: 8),
            alignment: Alignment.centerLeft,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.chevron_left_rounded, size: 22),
          label: const Text(
            'Attendance',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: Icon(
              Icons.more_horiz_rounded,
              color: CuPalette.blue(context),
            ),
            onSelected: (v) {
              switch (v) {
                case 'goal':
                  openGoalPicker();
                case 'mute':
                  ref
                      .read(appControllerProvider.notifier)
                      .toggleHideSubject(subject.subjectCode);
                case 'reset_goal':
                  _setSubjectGoal(prefs, null);
                case 'pdf':
                  PdfExportService.shareSubjectReport(
                    profile: snap.profile,
                    subject: subject,
                    lectures: lectures,
                    targetPercent: goalDouble,
                  );
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'goal', child: Text('Set Goal')),
              PopupMenuItem(
                value: 'mute',
                child: Text(isMuted ? 'Unhide' : 'Mute'),
              ),
              if (isCustomGoal)
                const PopupMenuItem(
                  value: 'reset_goal',
                  child: Text('Reset Override'),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'pdf', child: Text('Export PDF')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          6,
          16,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // Compact Header Card
          CuGroupedCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subject.subjectName,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    height: 1.2,
                    color: CuPalette.label(context),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: CuPalette.secondaryLabel(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            hideValues
                                ? '•••%'
                                : (hasClasses
                                    ? '${subject.percentage.toStringAsFixed(1)}%'
                                    : '—'),
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              height: 1.05,
                              color: hideValues
                                  ? CuPalette.secondaryLabel(context)
                                  : statusColor,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            hideValues
                                ? 'Classes hidden'
                                : '${subject.effectiveAttended} / ${subject.delivered} attended',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            openGoalPicker();
                          },
                          child: StatusPill(
                            label: 'Goal $effectiveGoal%',
                            color: isCustomGoal
                                ? CuPalette.indigoColor(context)
                                : CuPalette.secondaryLabel(context),
                          ),
                        ),
                        const SizedBox(height: 5),
                        StatusPill(
                          label: hideValues ? 'Hidden' : statusLabel,
                          color: hideValues
                              ? CuPalette.secondaryLabel(context)
                              : statusColor,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          CuSegmentedControl<_DetailTab>(
            segments: const [
              (_DetailTab.simulator, 'Simulator'),
              (_DetailTab.history, 'History'),
              (_DetailTab.plan, 'Plan'),
            ],
            selected: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: 12),

          if (_tab == _DetailTab.simulator)
            SubjectSimulatorTab(
              subject: subject,
              timetable: snap.timetable,
              holidayDates:
                  state.bundle?.academicCalendar.holidayDateSet ?? const {},
              goalPercent: effectiveGoal,
              isCustomGoal: isCustomGoal,
              extraAttend: _extraAttend,
              extraSkip: _extraSkip,
              hideValues: hideValues,
              onExtraAttendChanged: (v) => setState(() => _extraAttend = v),
              onExtraSkipChanged: (v) => setState(() => _extraSkip = v),
              onGoalChanged: (g) => _setSubjectGoal(prefs, g),
              onResetGoal: () => _setSubjectGoal(prefs, null),
            )
          else if (_tab == _DetailTab.history)
            SubjectHistoryTab(
              lectures: lectures,
              use24Hour: prefs.use24HourTime,
            )
          else
            SubjectPlanTab(
              subject: subject,
              course: course,
              goalPercent: effectiveGoal,
              isCustomGoal: isCustomGoal,
              isMuted: isMuted,
              onPickGoal: openGoalPicker,
              onToggleMute: (_) => ref
                  .read(appControllerProvider.notifier)
                  .toggleHideSubject(subject.subjectCode),
            ),
        ],
      ),
    );
  }
}
