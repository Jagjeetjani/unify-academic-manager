import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../features/attendance/attendance_helpers.dart';

/// Channel identifiers for smart notifications.
class SmartAlertChannel {
  const SmartAlertChannel._();
  static const String academicAlerts = 'academic_alerts';
  static const String examReminders = 'exam_reminders';
  static const String campusUpdates = 'campus_updates';
}

class SmartAlertItem {
  const SmartAlertItem({
    required this.id,
    required this.channelId,
    required this.title,
    required this.body,
    required this.payload,
  });

  final int id;
  final String channelId;
  final String title;
  final String body;
  final String payload;
}

class SmartAlertEvaluation {
  const SmartAlertEvaluation({
    required this.alerts,
    required this.updatedPrefs,
  });

  final List<SmartAlertItem> alerts;
  final AppPreferences updatedPrefs;
}

/// Pure-Dart, strictly deduplicated smart notification evaluator:
/// - First-sync guard (`previous == null || !prefs.hasEstablishedAlertBaseline`)
///   establishes silent baseline with ZERO notifications.
/// - Marks & Results diff alerts (grouped when multiple subjects update;
///   redacted when `prefs.hideCgpa` is enabled).
/// - Attendance once-per-crossing warnings (fires once when crossing `< goal%`
///   or hitting `0` safe bunks; clears only on recovery above threshold).
/// - Notices (new IDs only) & Pending Dues (`0 -> >0` or increase only).
class SmartAlertEngine {
  const SmartAlertEngine._();

  static String _fmtScore(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  static String _normCode(String raw) => raw.trim().toUpperCase();

  static SmartAlertEvaluation evaluate({
    required AcademicSnapshot? previous,
    required AcademicSnapshot next,
    required AppPreferences prefs,
  }) {
    final privacy = prefs.hideCgpa;
    final nextLowSet = Set<String>.from(prefs.alertedLowAttendanceSubjects);
    final nextNoticeIds = Set<String>.from(prefs.alertedNoticeIds);
    var nextAlertedDue = prefs.lastAlertedBalanceDue;

    // Seed current notice IDs and active low-attendance crossings silently on first sync.
    if (previous == null || !prefs.hasEstablishedAlertBaseline) {
      for (final n in next.notices) {
        final id = n.id.trim();
        if (id.isNotEmpty) nextNoticeIds.add(id);
      }
      final hidden = prefs.hiddenSubjectCodes.map(_normCode).toSet();
      for (final s in next.attendance) {
        final code = _normCode(s.subjectCode);
        if (code.isEmpty || hidden.contains(code) || s.delivered <= 0) continue;
        final goal = effectiveGoalPercentForSubject(prefs, s.subjectCode);
        final safeSkip = AttendancePredictor.safeToSkip(
          effectiveAttended: s.effectiveAttended,
          delivered: s.delivered,
          targetPercent: goal,
        );
        if (s.percentage < goal || safeSkip == 0) {
          nextLowSet.add(code);
        }
      }
      final initialDue = next.feeSummary?.balanceDue ?? 0.0;
      nextAlertedDue = initialDue > 0 ? initialDue : 0.0;

      return SmartAlertEvaluation(
        alerts: const [],
        updatedPrefs: prefs.copyWith(
          hasEstablishedAlertBaseline: true,
          alertedLowAttendanceSubjects: nextLowSet,
          alertedNoticeIds: nextNoticeIds,
          lastAlertedBalanceDue: nextAlertedDue,
        ),
      );
    }

    final alerts = <SmartAlertItem>[];

    // 1. Marks & Result Diff Alerts
    if (prefs.marksAlertsEnabled) {
      final prevMarksByCode = <String, SubjectMarks>{
        for (final m in previous.marks) _normCode(m.subjectCode): m,
      };
      final changedSubjects = <String, List<MarkComponent>>{};
      for (final cur in next.marks) {
        final code = _normCode(cur.subjectCode);
        final old = prevMarksByCode[code];
        final oldByTitle = <String, MarkComponent>{
          if (old != null)
            for (final c in old.components) c.title.trim().toLowerCase(): c,
        };
        final updated = <MarkComponent>[];
        for (final comp in cur.components) {
          final prevComp = oldByTitle[comp.title.trim().toLowerCase()];
          final isNew = prevComp == null ||
              (prevComp.obtained - comp.obtained).abs() > 0.01 ||
              (prevComp.maxMarks - comp.maxMarks).abs() > 0.01;
          if (isNew) updated.add(comp);
        }
        if (updated.isNotEmpty) {
          changedSubjects[cur.subjectName.trim().isNotEmpty
              ? cur.subjectName.trim()
              : cur.subjectCode] = updated;
        }
      }

      if (changedSubjects.isNotEmpty) {
        if (privacy) {
          alerts.add(const SmartAlertItem(
            id: 1101,
            channelId: SmartAlertChannel.academicAlerts,
            title: 'New marks published',
            body: 'New marks published in Unify',
            payload: 'route:academics_marks',
          ));
        } else if (changedSubjects.length == 1 &&
            changedSubjects.values.first.length == 1) {
          final subject = changedSubjects.keys.first;
          final comp = changedSubjects.values.first.first;
          alerts.add(SmartAlertItem(
            id: 1101,
            channelId: SmartAlertChannel.academicAlerts,
            title: 'New marks: $subject',
            body:
                '${comp.title} (${_fmtScore(comp.obtained)}/${_fmtScore(comp.maxMarks)})',
            payload: 'route:academics_marks',
          ));
        } else {
          final count = changedSubjects.length;
          alerts.add(SmartAlertItem(
            id: 1101,
            channelId: SmartAlertChannel.academicAlerts,
            title: 'New marks: $count subject${count == 1 ? '' : 's'} updated',
            body: changedSubjects.keys.take(3).join(', '),
            payload: 'route:academics_marks',
          ));
        }
      }

      if (next.results.length > previous.results.length) {
        final newest = next.results.last;
        alerts.add(SmartAlertItem(
          id: 1102,
          channelId: SmartAlertChannel.academicAlerts,
          title: privacy
              ? 'New semester result available'
              : 'Result declared: ${newest.semester}',
          body: privacy
              ? 'Open Unify to view your updated result.'
              : 'SGPA ${newest.sgpa.toStringAsFixed(2)}',
          payload: 'route:academics_results',
        ));
      }
    }

    // 2. Attendance Once-Per-Crossing Warnings
    final hidden = prefs.hiddenSubjectCodes.map(_normCode).toSet();
    final newlyFlagged = <(SubjectAttendance, double, int)>[];
    for (final s in next.attendance) {
      final code = _normCode(s.subjectCode);
      if (code.isEmpty || hidden.contains(code) || s.delivered <= 0) continue;
      final goal = effectiveGoalPercentForSubject(prefs, s.subjectCode);
      final safeSkip = AttendancePredictor.safeToSkip(
        effectiveAttended: s.effectiveAttended,
        delivered: s.delivered,
        targetPercent: goal,
      );
      final atRisk = s.percentage < goal || safeSkip == 0;
      if (atRisk) {
        if (!nextLowSet.contains(code)) {
          nextLowSet.add(code);
          if (prefs.attendanceWarningsEnabled) {
            newlyFlagged.add((s, goal, safeSkip));
          }
        }
      } else {
        // Recovered safely above threshold -> clear crossing flag so future drops re-alert.
        nextLowSet.remove(code);
      }
    }

    if (newlyFlagged.isNotEmpty) {
      if (privacy) {
        alerts.add(const SmartAlertItem(
          id: 1103,
          channelId: SmartAlertChannel.academicAlerts,
          title: 'Attendance warning',
          body: 'Attendance alert — open Unify to check',
          payload: 'route:attendance',
        ));
      } else if (newlyFlagged.length == 1) {
        final (s, goal, safeSkip) = newlyFlagged.first;
        final isShort = s.percentage < goal;
        alerts.add(SmartAlertItem(
          id: 1103,
          channelId: SmartAlertChannel.academicAlerts,
          title: isShort
              ? 'Below ${goal.round()}%: ${s.subjectName}'
              : '0 bunks left: ${s.subjectName}',
          body: isShort
              ? '${s.percentage.toStringAsFixed(1)}% (${s.effectiveAttended}/${s.delivered})'
              : 'At ${s.percentage.toStringAsFixed(1)}% — $safeSkip safe skips left',
          payload: 'route:attendance',
        ));
      } else {
        final count = newlyFlagged.length;
        alerts.add(SmartAlertItem(
          id: 1103,
          channelId: SmartAlertChannel.academicAlerts,
          title: 'Attendance warning ($count subjects)',
          body: newlyFlagged.map((e) => e.$1.subjectName).take(3).join(', '),
          payload: 'route:attendance',
        ));
      }
    }

    // 3. Notices & Pending Dues Alerts
    final newNotices = <NoticeItem>[];
    for (final n in next.notices) {
      final id = n.id.trim();
      if (id.isEmpty) continue;
      if (!nextNoticeIds.contains(id)) {
        nextNoticeIds.add(id);
        newNotices.add(n);
      }
    }
    if (prefs.noticesFeeAlertsEnabled && newNotices.isNotEmpty) {
      alerts.add(SmartAlertItem(
        id: 1104,
        channelId: SmartAlertChannel.campusUpdates,
        title: newNotices.length == 1
            ? 'New campus notice'
            : '${newNotices.length} new campus notices',
        body: newNotices.length == 1
            ? newNotices.first.title
            : newNotices.first.title,
        payload: 'route:notices',
      ));
    }

    final currentDue = next.feeSummary?.balanceDue ?? 0.0;
    if (currentDue <= 0) {
      nextAlertedDue = 0.0;
    } else if (nextAlertedDue <= 0 || currentDue > nextAlertedDue + 0.01) {
      if (prefs.noticesFeeAlertsEnabled) {
        alerts.add(SmartAlertItem(
          id: 1105,
          channelId: SmartAlertChannel.campusUpdates,
          title: privacy ? 'Fee update in Unify' : 'Pending fee due',
          body: privacy
              ? 'Pending fee due updated in Unify'
              : '₹${currentDue.round()} due — tap to view Fee Statements',
          payload: 'route:fees',
        ));
      }
      nextAlertedDue = currentDue;
    }

    return SmartAlertEvaluation(
      alerts: alerts,
      updatedPrefs: prefs.copyWith(
        hasEstablishedAlertBaseline: true,
        alertedLowAttendanceSubjects: nextLowSet,
        alertedNoticeIds: nextNoticeIds,
        lastAlertedBalanceDue: nextAlertedDue,
      ),
    );
  }
}
