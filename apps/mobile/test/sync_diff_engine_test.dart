import 'package:cu_pulse/features/dashboard/sync_diff_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portal_engine/portal_engine.dart';

void main() {
  final t0 = DateTime(2026, 12, 28, 9, 0);
  final t1 = DateTime(2026, 12, 28, 11, 30);

  AcademicSnapshot makeSnap({
    List<SubjectAttendance> attendance = const [],
    List<SubjectMarks> marks = const [],
    List<LeaveRecord> leaves = const [],
    List<ExamScheduleEntry> dateSheet = const [],
    DateTime? fetchedAt,
  }) =>
      AcademicSnapshot(
        portalId: 'cuims_mohali',
        fetchedAt: fetchedAt ?? t0,
        profile: const StudentProfile(uid: '23BCS00001', name: 'Sample Student'),
        attendance: attendance,
        marks: marks,
        leaves: leaves,
        dateSheet: dateSheet,
      );

  group('SyncDiffEngine', () {
    test('returns empty list on first-ever sync baseline', () {
      final diffs = SyncDiffEngine.computeDiff(
        previous: null,
        next: makeSnap(),
        syncTime: t0,
      );
      expect(diffs, isEmpty);
    });

    test('detects Absent, Present, Marks, Leave, and Datesheet Seat deltas', () {
      final prev = makeSnap(
        attendance: const [
          SubjectAttendance(
            subjectCode: '23CST-101',
            subjectName: 'Algorithms',
            delivered: 10,
            attended: 8,
          ),
          SubjectAttendance(
            subjectCode: '23CST-102',
            subjectName: 'Databases',
            delivered: 10,
            attended: 8,
          ),
        ],
        marks: const [
          SubjectMarks(
            subjectCode: '23CST-101',
            subjectName: 'Algorithms',
            components: [
              MarkComponent(title: 'MST 1', obtained: 15, maxMarks: 20),
            ],
          ),
        ],
        leaves: const [
          LeaveRecord(
            id: 'L1',
            type: 'Duty Leave',
            fromDate: '2026-12-20',
            toDate: '2026-12-20',
            reason: 'Event',
            status: 'Pending',
          ),
        ],
        dateSheet: const [
          ExamScheduleEntry(
            subjectCode: '23CST-101',
            subjectName: 'Algorithms',
            date: '2027-01-05',
            timeSlot: '09:30 AM - 12:30 PM',
            room: 'Block-C1',
            seatNo: '',
          ),
        ],
      );

      final next = makeSnap(
        fetchedAt: t1,
        attendance: const [
          SubjectAttendance(
            subjectCode: '23CST-101',
            subjectName: 'Algorithms',
            delivered: 11,
            attended: 8, // Marked Absent
          ),
          SubjectAttendance(
            subjectCode: '23CST-102',
            subjectName: 'Databases',
            delivered: 11,
            attended: 9, // Marked Present
          ),
        ],
        marks: const [
          SubjectMarks(
            subjectCode: '23CST-101',
            subjectName: 'Algorithms',
            components: [
              MarkComponent(title: 'MST 1', obtained: 15, maxMarks: 20),
              MarkComponent(title: 'Quiz 1', obtained: 8, maxMarks: 10),
            ],
          ),
        ],
        leaves: const [
          LeaveRecord(
            id: 'L1',
            type: 'Duty Leave',
            fromDate: '2026-12-20',
            toDate: '2026-12-20',
            reason: 'Event',
            status: 'Approved',
          ),
        ],
        dateSheet: const [
          ExamScheduleEntry(
            subjectCode: '23CST-101',
            subjectName: 'Algorithms',
            date: '2027-01-05',
            timeSlot: '09:30 AM - 12:30 PM',
            room: 'Block-C1',
            seatNo: 'B-14',
          ),
        ],
      );

      final diffs = SyncDiffEngine.computeDiff(
        previous: prev,
        next: next,
        syncTime: t1,
      );

      expect(diffs.length, 5);
      expect(diffs.any((d) => d.kind == SyncChangeKind.attendanceAbsent && d.title.contains('Marked Absent')), isTrue);
      expect(diffs.any((d) => d.kind == SyncChangeKind.attendancePresent && d.title.contains('Marked Present')), isTrue);
      expect(diffs.any((d) => d.kind == SyncChangeKind.marksPosted && d.subtitle == '8 / 10'), isTrue);
      expect(diffs.any((d) => d.kind == SyncChangeKind.leaveUpdated && d.title.contains('Approved')), isTrue);
      expect(diffs.any((d) => d.kind == SyncChangeKind.datesheetUpdated && d.title.contains('Seat Assigned')), isTrue);
    });
  });
}
