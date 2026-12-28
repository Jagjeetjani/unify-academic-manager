import 'package:cu_pulse/features/attendance/attendance_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

void main() {
  group('attendance_helpers goal & classification', () {
    test('effectiveGoalForSubject falls back to global target and clamps overrides', () {
      const prefs = AppPreferences(
        targetAttendance: 75.0,
        subjectGoals: {'23CST-201': 82, '23CST-202': 98, '23CST-203': 40},
      );
      expect(hasCustomGoal(prefs, '23cst-201'), isTrue);
      expect(hasCustomGoal(prefs, '23CST-999'), isFalse);
      expect(effectiveGoalForSubject(prefs, '23cst-201'), 82);
      expect(effectiveGoalForSubject(prefs, '23CST-202'), 95);
      expect(effectiveGoalForSubject(prefs, '23CST-203'), 60);
      expect(effectiveGoalForSubject(prefs, '23CST-999'), 75);
    });

    test('classifyAttendanceBand separates short, atGoal, safe & notStarted', () {
      const notStarted = SubjectAttendance(
        subjectCode: '23CST-1',
        subjectName: 'Course 1',
        delivered: 0,
        attended: 0,
      );
      const short = SubjectAttendance(
        subjectCode: '23CST-2',
        subjectName: 'Course 2',
        delivered: 20,
        attended: 14, // 70%
      );
      const atGoal = SubjectAttendance(
        subjectCode: '23CST-3',
        subjectName: 'Course 3',
        delivered: 20,
        attended: 15, // 75.0% exact — skipping 1 drops to 71.4%
      );
      const safe = SubjectAttendance(
        subjectCode: '23CST-4',
        subjectName: 'Course 4',
        delivered: 20,
        attended: 17, // 85% — safe to skip 2
      );
      expect(classifyAttendanceBand(notStarted, 75), AttendanceBand.notStarted);
      expect(classifyAttendanceBand(short, 75), AttendanceBand.short);
      expect(classifyAttendanceBand(atGoal, 75), AttendanceBand.atGoal);
      expect(classifyAttendanceBand(safe, 75), AttendanceBand.safe);
    });
  });

  group('generateUpcomingLectures & computePredictorProjection', () {
    test('merges 2-slot lab and cycles Present/Absent/Leave accurately', () {
      const labSubject = SubjectAttendance(
        subjectCode: '23CSP-201',
        subjectName: 'Sample Lab',
        delivered: 10,
        attended: 8, // 80%
        type: 'P',
      );
      const timetable = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '13:30',
          endTime: '14:20',
          subjectCode: '23CSP-201',
          subjectName: 'Sample Lab',
          room: 'Room Block-C3-101',
          teacherName: 'Faculty Sample',
          group: 'G1',
          sessionType: 'P',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '14:20',
          endTime: '15:10',
          subjectCode: '23CSP-201',
          subjectName: 'Sample Lab',
          room: 'C3-101',
          teacherName: 'Faculty Sample',
          group: 'G1',
          sessionType: 'P',
        ),
      ];

      // Start on a Sunday so offset=1 is Monday
      final start = DateTime(2026, 12, 27);
      final week = generateUpcomingLectures(
        subject: labSubject,
        timetable: timetable,
        startDate: start,
        horizonDays: 7,
      );
      expect(week.length, 1);
      expect(week.first.slotCount, 2);

      final twoWeeks = generateUpcomingLectures(
        subject: labSubject,
        timetable: timetable,
        startDate: start,
        horizonDays: 14,
      );
      expect(twoWeeks.length, 2);

      // Default: both Present -> (8 + 4) / (10 + 4) = 12/14 = 85.7%
      final allPresent = computePredictorProjection(
        subject: labSubject,
        lectures: twoWeeks,
        overrides: const {},
        goalPercent: 75,
      );
      expect(allPresent.presentCount, 4);
      expect(allPresent.absentCount, 0);
      expect(allPresent.leaveCount, 0);
      expect(allPresent.projectedPercentage, closeTo(85.71, 0.05));

      // Toggle first lab Absent (2), second lab Leave (neutral +0/+0) -> 8/12 = 66.67%
      final toggled = computePredictorProjection(
        subject: labSubject,
        lectures: twoWeeks,
        overrides: {
          twoWeeks[0].id: UpcomingLectureStatus.absent,
          twoWeeks[1].id: UpcomingLectureStatus.leave,
        },
        goalPercent: 75,
      );
      expect(toggled.presentCount, 0);
      expect(toggled.absentCount, 2);
      expect(toggled.leaveCount, 2);
      expect(toggled.projectedAttended, 8);
      expect(toggled.projectedDelivered, 12);
      expect(toggled.projectedPercentage, closeTo(66.67, 0.05));

      // Leave-only keeps attendance strictly unchanged vs subject baseline (8/10 = 80%)
      final onlyLeave = computePredictorProjection(
        subject: labSubject,
        lectures: [twoWeeks[0]],
        overrides: {twoWeeks[0].id: UpcomingLectureStatus.leave},
        goalPercent: 75,
      );
      expect(onlyLeave.projectedAttended, labSubject.effectiveAttended);
      expect(onlyLeave.projectedDelivered, labSubject.delivered);
      expect(onlyLeave.projectedPercentage, closeTo(80.0, 0.001));
      expect(onlyLeave.leaveCount, 2);
      expect(
        onlyLeave.safeToSkipAfter,
        AttendancePredictor.safeToSkip(
          effectiveAttended: labSubject.effectiveAttended,
          delivered: labSubject.delivered,
          targetPercent: 75,
        ),
      );
      expect(
        onlyLeave.mustAttendAfter,
        AttendancePredictor.mustAttend(
          effectiveAttended: labSubject.effectiveAttended,
          delivered: labSubject.delivered,
          targetPercent: 75,
        ),
      );

      // Zero-day horizon returns empty cleanly
      final zeroDays = generateUpcomingLectures(
        subject: labSubject,
        timetable: timetable,
        startDate: start,
        horizonDays: 0,
      );
      expect(zeroDays, isEmpty);
    });
  });

  group('computeTrajectorySeries', () {
    test('detects firstHitGoalPoint, firstDropBelowGoalPoint & slotCount=2 weighting', () {
      const labTimetable = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '13:30',
          endTime: '14:20',
          subjectCode: '23CSP-301',
          subjectName: 'Lab Course',
          room: 'C3-101',
          teacherName: 'Faculty Sample',
          group: 'G1',
          sessionType: 'P',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '14:20',
          endTime: '15:10',
          subjectCode: '23CSP-301',
          subjectName: 'Lab Course',
          room: 'C3-101',
          teacherName: 'Faculty Sample',
          group: 'G1',
          sessionType: 'P',
        ),
      ];
      final start = DateTime(2026, 12, 27); // Sun -> next Mondays are Dec 28 & Jan 4

      // Start short: 14 / 20 = 70.0% -> +2 Present = 16/22 (72.7%) -> +2 Present = 18/24 (75.0%!)
      const shortSubj = SubjectAttendance(
        subjectCode: '23CSP-301',
        subjectName: 'Lab Course',
        delivered: 20,
        attended: 14,
        type: 'P',
      );
      final occs = generateUpcomingLectures(
        subject: shortSubj,
        timetable: labTimetable,
        startDate: start,
        horizonDays: 14,
      );
      expect(occs.length, 2);
      expect(occs.first.slotCount, 2);

      final hitSeries = computeTrajectorySeries(
        subject: shortSubj,
        occurrences: occs,
        states: const {},
        goalPercent: 75,
      );
      expect(hitSeries.startPercent, closeTo(70.0, 0.01));
      expect(hitSeries.points[0].runningPercent, closeTo(72.73, 0.05));
      expect(hitSeries.points[1].runningPercent, closeTo(75.0, 0.01));
      expect(hitSeries.firstHitGoalPoint, isNotNull);
      expect(hitSeries.firstHitGoalPoint!.occurrence.id, occs[1].id);
      expect(hitSeries.firstDropBelowGoalPoint, isNull);
      expect(hitSeries.presentSlots, 4);
      expect(hitSeries.absentSlots, 0);
      expect(hitSeries.leaveSlots, 0);

      // Start safe: 15 / 20 = 75.0% -> Absent(2) = 15/22 (68.18%) -> Leave(2) = STRICTLY 15/22 (68.18%)
      const goalSubj = SubjectAttendance(
        subjectCode: '23CSP-301',
        subjectName: 'Lab Course',
        delivered: 20,
        attended: 15,
        type: 'P',
      );
      final dropSeries = computeTrajectorySeries(
        subject: goalSubj,
        occurrences: occs,
        states: {
          occs[0].id: UpcomingLectureStatus.absent,
          occs[1].id: UpcomingLectureStatus.leave,
        },
        goalPercent: 75,
      );
      expect(dropSeries.firstDropBelowGoalPoint, isNotNull);
      expect(dropSeries.firstDropBelowGoalPoint!.occurrence.id, occs[0].id);
      expect(dropSeries.presentSlots, 0);
      expect(dropSeries.absentSlots, 2);
      expect(dropSeries.leaveSlots, 2);
      // Verify Leave point kept attended, delivered, and runningPercent strictly equal
      expect(dropSeries.points[1].runningAttended, dropSeries.points[0].runningAttended);
      expect(dropSeries.points[1].runningDelivered, dropSeries.points[0].runningDelivered);
      expect(dropSeries.points[1].runningPercent, equals(dropSeries.points[0].runningPercent));
      expect(dropSeries.endPercent, closeTo(68.18, 0.05));
      expect(dropSeries.finalAttended, 15);
      expect(dropSeries.finalDelivered, 22);

      // Empty occurrences (horizonDays == 0) stay neutral without NaN
      final emptySeries = computeTrajectorySeries(
        subject: goalSubj,
        occurrences: const [],
        states: const {},
        goalPercent: 75,
      );
      expect(emptySeries.points, isEmpty);
      expect(emptySeries.startPercent, closeTo(75.0, 0.001));
      expect(emptySeries.endPercent, equals(emptySeries.startPercent));
      expect(emptySeries.deltaPercent, equals(0.0));
    });
  });
}
