import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'attendance_helpers.dart';
import 'widgets/goal_picker_sheet.dart';
import 'widgets/subject_course_plan_tab.dart';
import 'widgets/subject_history_tab.dart';
import 'widgets/subject_predictor_tab.dart';

enum _DetailTab { predictor, history, coursePlan }

class SubjectDetailPage extends ConsumerStatefulWidget {
  const SubjectDetailPage({super.key, required this.subjectCode});
  final String subjectCode;

  @override
  ConsumerState<SubjectDetailPage> createState() => _SubjectDetailPageState();
}

class _SubjectDetailPageState extends ConsumerState<SubjectDetailPage> {
  _DetailTab _tab = _DetailTab.predictor;
  int _horizonDays = 14;
  final Map<String, UpcomingLectureStatus> _lectureOverrides = {};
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

  void _setLectureState(
    UpcomingLecture lec,
    UpcomingLectureStatus next,
  ) {
    setState(() {
      if (next == UpcomingLectureStatus.present) {
        _lectureOverrides.remove(lec.id);
      } else {
        _lectureOverrides[lec.id] = next;
      }
    });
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

    final band = classifyAttendanceBand(subject, effectiveGoal);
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
    switch (band) {
      case AttendanceBand.notStarted:
        statusColor = CuPalette.secondaryLabel(context);
        statusLabel = 'No classes';
      case AttendanceBand.short:
        statusColor = CuPalette.red(context);
        statusLabel = 'Need $need';
      case AttendanceBand.atGoal:
        statusColor = CuPalette.orange(context);
        statusLabel = 'At goal';
      case AttendanceBand.safe:
        statusColor = CuPalette.green(context);
        statusLabel = 'Skip $skip';
    }

    final typeLabel = switch (subject.type.toUpperCase()) {
      'P' => 'LAB',
      'T' => 'TUT',
      _ => 'LEC',
    };
    final credits = subject.credits > 0
        ? subject.credits
        : (course != null && course.credits > 0 ? course.credits : 0.0);
    final subtitle = [
      subject.subjectCode.trim(),
      typeLabel,
      if (credits > 0)
        '${credits == credits.roundToDouble() ? credits.toInt() : credits.toStringAsFixed(1)} cr',
      if (isCustomGoal) 'Goal $effectiveGoal%',
    ].where((p) => p.isNotEmpty).join(' · ');

    void openGoalSliderSheet() => showSubjectGoalSliderSheet(
          context,
          subject: subject,
          globalGoal: globalGoal,
          currentOverride: goalOverride,
          onChanged: (g) => _setSubjectGoal(prefs, g),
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
                  openGoalSliderSheet();
                case 'reset_goal':
                  _setSubjectGoal(prefs, null);
                case 'mute':
                  ref
                      .read(appControllerProvider.notifier)
                      .toggleHideSubject(subject.subjectCode);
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
              const PopupMenuItem(
                value: 'goal',
                child: Text('Set Custom Goal'),
              ),
              if (isCustomGoal)
                const PopupMenuItem(
                  value: 'reset_goal',
                  child: Text('Reset Goal to Global'),
                ),
              PopupMenuItem(
                value: 'mute',
                child: Text(isMuted ? 'Unhide' : 'Mute'),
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
          // Shared Compact Apple HIG Header Card (zero mini ring)
          CuGroupedCard(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subject.subjectName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          height: 1.2,
                          color: CuPalette.label(context),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: CuPalette.secondaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hideValues
                          ? '•••%'
                          : (hasClasses
                              ? '${subject.percentage.toStringAsFixed(1)}%'
                              : '—'),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        height: 1.05,
                        color: hideValues
                            ? CuPalette.secondaryLabel(context)
                            : statusColor,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hideValues
                          ? 'Hidden'
                          : '${subject.effectiveAttended} / ${subject.delivered} · $statusLabel',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: CuPalette.secondaryLabel(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          CuSegmentedControl<_DetailTab>(
            segments: const [
              (_DetailTab.predictor, 'Predictor'),
              (_DetailTab.history, 'History'),
              (_DetailTab.coursePlan, 'Course Plan'),
            ],
            selected: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: 12),

          if (_tab == _DetailTab.predictor)
            SubjectPredictorTab(
              subject: subject,
              timetable: snap.timetable,
              holidayDates:
                  state.bundle?.academicCalendar.holidayDateSet ?? const {},
              goalPercent: effectiveGoal,
              horizonDays: _horizonDays,
              overrides: _lectureOverrides,
              extraAttend: _extraAttend,
              extraSkip: _extraSkip,
              use24Hour: prefs.use24HourTime,
              hideValues: hideValues,
              onHorizonChanged: (d) => setState(() => _horizonDays = d),
              onSetLectureState: _setLectureState,
              onResetLectures: () => setState(_lectureOverrides.clear),
              onExtraAttendChanged: (v) => setState(() => _extraAttend = v),
              onExtraSkipChanged: (v) => setState(() => _extraSkip = v),
            )
          else if (_tab == _DetailTab.history)
            SubjectHistoryTab(
              lectures: lectures,
              use24Hour: prefs.use24HourTime,
            )
          else
            SubjectCoursePlanTab(
              subject: subject,
              course: course,
              isDemoMode: state.isDemoMode,
              goalPercent: effectiveGoal,
              isCustomGoal: isCustomGoal,
              isMuted: isMuted,
              onPickGoal: openGoalSliderSheet,
              onToggleMute: (_) => ref
                  .read(appControllerProvider.notifier)
                  .toggleHideSubject(subject.subjectCode),
              onFetchPdf: (code, url) => ref
                  .read(appControllerProvider.notifier)
                  .fetchLecturePlanPdf(code, url),
              lastFetchError: () =>
                  ref.read(appControllerProvider.notifier).lastLecturePlanError,
            ),
        ],
      ),
    );
  }
}
