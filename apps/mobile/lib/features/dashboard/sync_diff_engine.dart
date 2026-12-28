import 'package:portal_engine/portal_engine.dart';

enum SyncChangeKind {
  attendanceAbsent,
  attendancePresent,
  attendanceLeave,
  marksPosted,
  leaveUpdated,
  datesheetUpdated,
}

class SyncChangeItem {
  const SyncChangeItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.route,
    required this.createdAtIso,
    this.maskedSubtitle = '',
  });

  final String id;
  final SyncChangeKind kind;
  final String title;
  final String subtitle;
  final String maskedSubtitle;
  final String route;
  final String createdAtIso;

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'subtitle': subtitle,
        'maskedSubtitle': maskedSubtitle,
        'route': route,
        'createdAtIso': createdAtIso,
      };

  factory SyncChangeItem.fromJson(Map<String, dynamic> j) => SyncChangeItem(
        id: j['id'] as String? ?? '',
        kind: SyncChangeKind.values.firstWhere(
          (k) => k.name == j['kind'],
          orElse: () => SyncChangeKind.attendancePresent,
        ),
        title: j['title'] as String? ?? '',
        subtitle: j['subtitle'] as String? ?? '',
        maskedSubtitle: j['maskedSubtitle'] as String? ?? '',
        route: j['route'] as String? ?? '/home',
        createdAtIso: j['createdAtIso'] as String? ?? '',
      );
}

/// Pure-Dart CUIMS sync diff engine comparing previous vs newly synced snapshots
/// across attendance, marks, leaves, and datesheet seat assignments.
class SyncDiffEngine {
  const SyncDiffEngine._();

  static const int maxItems = 5;

  static String _fmtScore(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  static String _attKey(SubjectAttendance s) =>
      '${s.subjectCode.trim().toUpperCase()}|${s.type.trim().toUpperCase()}';

  static String _leaveKey(LeaveRecord l) {
    final id = l.id.trim();
    if (id.isNotEmpty) return id;
    return '${l.type.trim().toLowerCase()}|${l.fromDate.trim()}|${l.toDate.trim()}';
  }

  static String _examKey(ExamScheduleEntry e) =>
      '${e.subjectCode.trim().toUpperCase()}|${e.category.trim().toUpperCase()}';

  /// Compares [previous] vs [next] and returns up to [maxItems] high-value diffs.
  /// Returns an empty list on first-ever sync (`previous == null`) to establish
  /// a silent baseline without flooding fake changes.
  static List<SyncChangeItem> computeDiff({
    required AcademicSnapshot? previous,
    required AcademicSnapshot next,
    required DateTime syncTime,
  }) {
    if (previous == null) return const [];
    final iso = syncTime.toIso8601String();
    final items = <SyncChangeItem>[];

    // 1. Attendance deltas (absent, DL/ML, present)
    final prevAtt = <String, SubjectAttendance>{
      for (final s in previous.attendance) _attKey(s): s,
    };
    for (final cur in next.attendance) {
      final old = prevAtt[_attKey(cur)];
      if (old == null) continue;
      final delDelta = cur.delivered - old.delivered;
      final attDelta = cur.attended - old.attended;
      final leaveDelta =
          (cur.dutyLeave - old.dutyLeave) + (cur.medicalLeave - old.medicalLeave);
      final route = '/attendance/${Uri.encodeComponent(cur.subjectCode)}';

      if (leaveDelta > 0) {
        items.add(SyncChangeItem(
          id: 'dl_${cur.subjectCode}_${cur.delivered}_$leaveDelta',
          kind: SyncChangeKind.attendanceLeave,
          title: '${cur.subjectName} · DL/ML Added',
          subtitle: '+$leaveDelta leave · ${cur.effectiveAttended}/${cur.delivered}',
          maskedSubtitle: '+$leaveDelta leave added',
          route: route,
          createdAtIso: iso,
        ));
      } else if (delDelta > attDelta && delDelta > 0) {
        final pct = cur.delivered > 0
            ? '${cur.percentage.toStringAsFixed(1)}%'
            : '—';
        items.add(SyncChangeItem(
          id: 'abs_${cur.subjectCode}_${cur.delivered}_${cur.attended}',
          kind: SyncChangeKind.attendanceAbsent,
          title: '${cur.subjectName} · Marked Absent',
          subtitle: '${cur.effectiveAttended}/${cur.delivered} ($pct)',
          maskedSubtitle: 'Attendance updated',
          route: route,
          createdAtIso: iso,
        ));
      } else if (attDelta > 0) {
        final pct = cur.delivered > 0
            ? '${cur.percentage.toStringAsFixed(1)}%'
            : '—';
        items.add(SyncChangeItem(
          id: 'pres_${cur.subjectCode}_${cur.delivered}_${cur.attended}',
          kind: SyncChangeKind.attendancePresent,
          title: '${cur.subjectName} · Marked Present',
          subtitle: '${cur.effectiveAttended}/${cur.delivered} ($pct)',
          maskedSubtitle: 'Attendance updated',
          route: route,
          createdAtIso: iso,
        ));
      }
    }

    // 2. Marks deltas (new or updated component)
    final prevMarks = <String, SubjectMarks>{
      for (final m in previous.marks) m.subjectCode.trim().toUpperCase(): m,
    };
    for (final cur in next.marks) {
      final old = prevMarks[cur.subjectCode.trim().toUpperCase()];
      final oldComps = <String, MarkComponent>{
        if (old != null)
          for (final c in old.components) c.title.trim().toLowerCase(): c,
      };
      for (final comp in cur.components) {
        final prevComp = oldComps[comp.title.trim().toLowerCase()];
        final changed = prevComp == null ||
            (prevComp.obtained - comp.obtained).abs() > 0.01 ||
            (prevComp.maxMarks - comp.maxMarks).abs() > 0.01;
        if (!changed) continue;
        items.add(SyncChangeItem(
          id: 'marks_${cur.subjectCode}_${comp.title}_${comp.obtained}',
          kind: SyncChangeKind.marksPosted,
          title: 'Marks Posted · ${cur.subjectName} ${comp.title}',
          subtitle: '${_fmtScore(comp.obtained)} / ${_fmtScore(comp.maxMarks)}',
          maskedSubtitle: 'New score available',
          route: '/academics',
          createdAtIso: iso,
        ));
      }
    }

    // 3. Leave status updates
    final prevLeaves = <String, LeaveRecord>{
      for (final l in previous.leaves) _leaveKey(l): l,
    };
    for (final cur in next.leaves) {
      final old = prevLeaves[_leaveKey(cur)];
      final statusChanged = old == null ||
          old.status.trim().toLowerCase() != cur.status.trim().toLowerCase();
      if (!statusChanged) continue;
      final dateRange = cur.toDate.trim().isNotEmpty &&
              cur.toDate.trim() != cur.fromDate.trim()
          ? '${cur.fromDate} – ${cur.toDate}'
          : cur.fromDate;
      items.add(SyncChangeItem(
        id: 'leave_${_leaveKey(cur)}_${cur.status}',
        kind: SyncChangeKind.leaveUpdated,
        title: '${cur.type} · ${cur.status}',
        subtitle: dateRange.isNotEmpty ? dateRange : 'Status updated',
        maskedSubtitle: 'Leave status updated',
        route: '/leaves',
        createdAtIso: iso,
      ));
    }

    // 4. Datesheet updates (new exam or hall/seat assigned)
    final prevExams = <String, ExamScheduleEntry>{
      for (final e in previous.dateSheet) _examKey(e): e,
    };
    for (final cur in next.dateSheet) {
      final old = prevExams[_examKey(cur)];
      final seatAssigned = (old == null && cur.seatNo.trim().isNotEmpty) ||
          (old != null &&
              old.seatNo.trim() != cur.seatNo.trim() &&
              cur.seatNo.trim().isNotEmpty);
      final roomChanged = old != null &&
          old.room.trim() != cur.room.trim() &&
          cur.room.trim().isNotEmpty;
      final isNew = old == null;
      if (!isNew && !seatAssigned && !roomChanged) continue;

      final detailParts = [
        cur.subjectName,
        if (cur.room.trim().isNotEmpty) cur.room.trim(),
        if (cur.seatNo.trim().isNotEmpty) 'Seat ${cur.seatNo.trim()}',
        if (cur.date.trim().isNotEmpty) cur.date.trim(),
      ];
      items.add(SyncChangeItem(
        id: 'exam_${_examKey(cur)}_${cur.room}_${cur.seatNo}',
        kind: SyncChangeKind.datesheetUpdated,
        title: seatAssigned
            ? 'Datesheet Updated · Seat Assigned'
            : 'Datesheet Updated · ${cur.subjectName}',
        subtitle: detailParts.join(' · '),
        maskedSubtitle: detailParts.join(' · '),
        route: '/datesheet',
        createdAtIso: iso,
      ));
    }

    // Prioritize high-signal events cleanly: Absent -> Marks -> Leave -> Datesheet -> DL/ML -> Present
    int rank(SyncChangeKind k) => switch (k) {
          SyncChangeKind.attendanceAbsent => 0,
          SyncChangeKind.marksPosted => 1,
          SyncChangeKind.leaveUpdated => 2,
          SyncChangeKind.datesheetUpdated => 3,
          SyncChangeKind.attendanceLeave => 4,
          SyncChangeKind.attendancePresent => 5,
        };
    items.sort((a, b) => rank(a.kind).compareTo(rank(b.kind)));
    return items.take(maxItems).toList();
  }

  /// Parses serialized items stored inside `AppPreferences.lastSyncChangesJson`.
  static List<SyncChangeItem> decode(List<Map<String, dynamic>> raw) => raw
      .map(SyncChangeItem.fromJson)
      .where((e) => e.title.trim().isNotEmpty)
      .toList();

  /// Clean synthetic demo diffs (zero PII) so Demo Mode previews "What Changed".
  static List<SyncChangeItem> demoChanges(DateTime now) {
    final iso = now.subtract(const Duration(minutes: 24)).toIso8601String();
    return [
      SyncChangeItem(
        id: 'demo_marks_1',
        kind: SyncChangeKind.marksPosted,
        title: 'Marks Posted · Design & Analysis of Algorithms MST 1',
        subtitle: '17 / 20',
        maskedSubtitle: 'New score available',
        route: '/academics',
        createdAtIso: iso,
      ),
      SyncChangeItem(
        id: 'demo_att_1',
        kind: SyncChangeKind.attendancePresent,
        title: 'Database Systems · Marked Present',
        subtitle: 'Sample lecture synced',
        maskedSubtitle: 'Attendance updated',
        route: '/attendance',
        createdAtIso: iso,
      ),
    ];
  }
}
