import 'package:portal_engine/portal_engine.dart';
import '../models/planner_models.dart';

/// Compares previous and newly synced snapshots to produce human-readable delta alerts.
class SnapshotDiffEngine {
  const SnapshotDiffEngine._();

  static List<ChangeAlert> diff({
    required AcademicSnapshot previous,
    required AcademicSnapshot next,
    DateTime? now,
  }) {
    final ts = (now ?? DateTime.now()).toIso8601String();
    final alerts = <ChangeAlert>[];
    var seq = 0;
    String nextId(String prefix) => '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${seq++}';

    // 1. Attendance changes
    final prevAtt = {for (final a in previous.attendance) a.subjectCode: a};
    for (final cur in next.attendance) {
      final old = prevAtt[cur.subjectCode];
      if (old == null || cur.delivered == old.delivered && cur.effectiveAttended == old.effectiveAttended) {
        continue;
      }
      final deltaPct = cur.percentage - old.percentage;
      final dir = deltaPct >= 0 ? 'up' : 'down';
      alerts.add(ChangeAlert(
        id: nextId('att'),
        category: 'Attendance',
        title: '${cur.subjectName} attendance went $dir',
        body: '${old.percentage.toStringAsFixed(1)}% → ${cur.percentage.toStringAsFixed(1)}% (${cur.effectiveAttended}/${cur.delivered})',
        createdAtIso: ts,
      ));
    }

    // 2. Marks updates
    final prevMarks = {for (final m in previous.marks) m.subjectCode: m};
    for (final cur in next.marks) {
      final old = prevMarks[cur.subjectCode];
      if (old == null) {
        alerts.add(ChangeAlert(
          id: nextId('mrk'),
          category: 'Marks',
          title: 'New marks published: ${cur.subjectName}',
          body: cur.components.length == 1
              ? '1 assessment available'
              : '${cur.components.length} assessments available',
          createdAtIso: ts,
        ));
        continue;
      }
      if (cur.components.length != old.components.length ||
          (cur.totalObtained - old.totalObtained).abs() > 0.01) {
        alerts.add(ChangeAlert(
          id: nextId('mrk'),
          category: 'Marks',
          title: 'Marks updated: ${cur.subjectName}',
          body: '${old.totalObtained.toStringAsFixed(1)} → ${cur.totalObtained.toStringAsFixed(1)} / ${cur.totalMax.toStringAsFixed(1)}',
          createdAtIso: ts,
        ));
      }
    }

    // 3. Timetable room/time shifts
    final prevRooms = {
      for (final t in previous.timetable)
        '${t.dayOfWeek}|${t.startTime}|${t.subjectCode}': t.room,
    };
    for (final cur in next.timetable) {
      final k = '${cur.dayOfWeek}|${cur.startTime}|${cur.subjectCode}';
      final oldRoom = prevRooms[k];
      if (oldRoom != null && oldRoom != cur.room && cur.room.isNotEmpty) {
        alerts.add(ChangeAlert(
          id: nextId('tt'),
          category: 'Timetable',
          title: 'Room changed: ${cur.subjectName}',
          body: '${cur.dayOfWeek} ${cur.startTime}: $oldRoom → ${cur.room}',
          createdAtIso: ts,
        ));
      }
    }

    // 4. New semester results
    if (next.results.length > previous.results.length) {
      final newest = next.results.last;
      alerts.add(ChangeAlert(
        id: nextId('res'),
        category: 'Result',
        title: 'Result declared: ${newest.semester}',
        body: 'SGPA ${newest.sgpa.toStringAsFixed(2)} • CGPA ${newest.cgpa.toStringAsFixed(2)}',
        createdAtIso: ts,
      ));
    }

    // 5. New notices
    final prevNoticeIds = previous.notices.map((n) => n.title).toSet();
    for (final n in next.notices) {
      if (!prevNoticeIds.contains(n.title)) {
        alerts.add(ChangeAlert(
          id: nextId('ntc'),
          category: 'Notice',
          title: n.title,
          body: n.category,
          createdAtIso: ts,
        ));
      }
    }

    return alerts;
  }
}
