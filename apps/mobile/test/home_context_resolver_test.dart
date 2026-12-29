import 'package:cu_pulse/core/services/notification_service.dart';
import 'package:cu_pulse/features/campus/datesheet_helpers.dart';
import 'package:cu_pulse/features/dashboard/home_context_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

void main() {
  const prefs = AppPreferences(targetAttendance: 75.0, use24HourTime: false);
  const attendance = [
    SubjectAttendance(
      subjectCode: '23CST-101',
      subjectName: 'Algorithms',
      delivered: 20,
      attended: 14, // 70%
    ),
    SubjectAttendance(
      subjectCode: '23CST-102',
      subjectName: 'Databases',
      delivered: 20,
      attended: 17, // 85%
    ),
  ];
  const timetable = [
    TimetableSlot(
      dayOfWeek: 'Mon',
      startTime: '12:00',
      endTime: '12:50',
      subjectCode: '23CST-101',
      subjectName: 'Algorithms',
      room: 'Room Block-C1-201',
      sessionType: 'L',
    ),
    TimetableSlot(
      dayOfWeek: 'Mon',
      startTime: '14:30',
      endTime: '15:20',
      subjectCode: '23CST-102',
      subjectName: 'Databases',
      room: 'C2-104',
      sessionType: 'L',
    ),
    TimetableSlot(
      dayOfWeek: 'Tue',
      startTime: '09:30',
      endTime: '10:20',
      subjectCode: '23CST-102',
      subjectName: 'Databases',
      room: 'C2-104',
      sessionType: 'L',
    ),
  ];

  group('HomeContextResolver', () {
    test('prioritizes Exam Mode (<= 48h) over Class and Meal modes with stage & Room TBA/confirmed', () {
      const upcomingExam = ExamScheduleEntry(
        subjectCode: '23CST-101',
        subjectName: 'ALGORITHMS',
        date: '2026-12-29',
        timeSlot: '09:30 AM - 12:30 PM',
        room: 'Block-B1',
        seatNo: 'A-12',
        category: 'Final',
      );

      final tbaCards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 12, 15), // ~21h 15m before exam
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [upcomingExam],
        prefs: prefs,
        hasHostelMess: true,
      );

      expect(tbaCards.first.mode, HomeContextMode.exam);
      expect(tbaCards.first.kicker, 'NEXT EXAM');
      expect(tbaCards.first.badgeLabel, 'IN 21H 15M');
      expect(tbaCards.first.title, 'Algorithms');
      expect(tbaCards.first.subtitle, contains('Block B1'));
      expect(tbaCards.first.subtitle, contains('Slot A-12'));
      expect(tbaCards.first.examStageBadge, 'Final');
      expect(tbaCards.first.roomStatusLabel, 'Room: TBA');
      expect(tbaCards.first.roomConfirmed, isFalse);
      expect(tbaCards.first.dockedStrip?.action, HomeDockedAction.qr);
      expect(tbaCards.any((c) => c.mode == HomeContextMode.classHours), isTrue);

      // Once Important Message confirms room & updated block for the same exam date
      final confirmedCards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 27, 10, 0), // ~47h 30m before exam -> IN 2 DAYS
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [upcomingExam],
        prefs: prefs,
        hasHostelMess: false,
        importantMessages: const [
          'Pending Documents: Submit migration certificate at Block-B1 Room No. 208.',
          'Exam Seating Notice: 23CST-101 Algorithms on 29 Dec 2026 in Room No. 305, Block B4.',
        ],
      );
      expect(confirmedCards.first.badgeLabel, 'IN 2 DAYS');
      expect(confirmedCards.first.roomStatusLabel, 'Room 305');
      expect(confirmedCards.first.roomConfirmed, isTrue);
      expect(confirmedCards.first.subtitle, contains('Block B4'));

      // > 48h away does NOT trigger Exam Mode
      final farCards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 27, 6, 0), // 51h 30m before exam
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [upcomingExam],
        prefs: prefs,
        hasHostelMess: false,
      );
      expect(farCards.any((c) => c.mode == HomeContextMode.exam), isFalse);

      // Exam reminder formatter reflects stage, Block, Slot, and Room: TBA -> Room 305
      final tbaReminder = NotificationService.formatExamReminderContent(
        exam: upcomingExam,
        roomMatch: null,
        leadLabel: 'tomorrow',
      );
      expect(tbaReminder.title, contains('Final'));
      expect(tbaReminder.body, contains('Block B1'));
      expect(tbaReminder.body, contains('Slot A-12'));
      expect(tbaReminder.body, contains('Room: TBA'));
      expect(tbaReminder.roomConfirmed, isFalse);

      final matches = matchExamRooms(
        const [upcomingExam],
        const [
          'Exam Seating Notice: 23CST-101 Algorithms on 29 Dec 2026 in Room No. 305, Block B4.',
        ],
      );
      final confirmedReminder = NotificationService.formatExamReminderContent(
        exam: upcomingExam,
        roomMatch: matches[examMatchKey(upcomingExam)],
        leadLabel: 'in 2h',
      );
      expect(confirmedReminder.body, contains('Block B4'));
      expect(confirmedReminder.body, contains('Room 305'));
      expect(confirmedReminder.roomConfirmed, isTrue);
    });

    test('prioritizes live Class over active Meal with next class attendance %', () {
      final cards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 12, 15), // Mon 12:15 PM (inside class & lunch)
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: true,
      );

      expect(cards.first.mode, HomeContextMode.classHours);
      expect(cards.first.kicker, 'LIVE');
      expect(cards.first.title, 'Algorithms');
      expect(cards.first.rightBadgeLabel, "70% · Don't miss");
      expect(cards.first.progress, closeTo(0.30, 0.05));
      expect(cards.first.dockedStrip?.text, contains('Databases'));
      expect(cards.first.dockedStrip?.attendancePercent, 85);
    });

    test('shows Meal Mode for hostellers and skips it for day scholars', () {
      final hosteller = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 13, 15), // Mon 1:15 PM (Lunch, no live class)
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: true,
      );
      expect(hosteller.first.mode, HomeContextMode.meal);
      expect(hosteller.first.kicker, 'LUNCH LIVE');
      expect(hosteller.first.showOpenQrButton, isTrue);
      expect(hosteller.first.dockedStrip?.text, contains('Databases'));
      expect(hosteller.first.dockedStrip?.attendancePercent, 85);

      final dayScholar = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 13, 15),
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: false,
      );
      expect(dayScholar.any((c) => c.mode == HomeContextMode.meal), isFalse);
      expect(dayScholar.first.mode, HomeContextMode.dayBrief);
    });

    test('shows Off-Hours tomorrow preview after last class', () {
      final cards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 18, 30), // Mon evening (no live class/meal)
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: true,
      );
      expect(cards.first.mode, HomeContextMode.dayBrief);
      expect(cards.first.kicker, 'ALL DONE FOR TODAY');
      expect(cards.first.badgeLabel, 'TOMORROW');
      expect(cards.first.title, 'Databases');
      expect(cards.first.rightBadgeLabel, '85%');
    });

    test('shows upcoming meal card within 45m before start for hostellers and respects weekend timings', () {
      // Monday 3:56 PM -> Snacks in 34m (4:30 – 6:00 PM)
      final cards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 15, 56),
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'boys'),
        hasHostelMess: true,
      );
      expect(cards.first.mode, HomeContextMode.meal);
      expect(cards.first.kicker, 'SNACKS IN 34m');
      expect(cards.first.badgeLabel, '4:30 – 6:00 PM');

      // Day scholar never receives meal hero cards
      final dsCards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 15, 56),
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'dayScholar'),
        hasHostelMess: false,
      );
      expect(dsCards.any((c) => c.mode == HomeContextMode.meal), isFalse);
    });
  });
}
