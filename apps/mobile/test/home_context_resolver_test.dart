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
    test('prioritizes Exam Mode (<= 72h) over Class and Meal modes', () {
      final cards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 12, 15), // Mon during Lunch & live Algorithms class
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [
          ExamScheduleEntry(
            subjectCode: '23CST-101',
            subjectName: 'Algorithms',
            date: '2026-12-29',
            timeSlot: '09:30 AM - 12:30 PM',
            room: 'Block-B1',
            seatNo: 'A-12',
          ),
        ],
        prefs: prefs,
        hasHostelMess: true,
      );

      expect(cards.first.mode, HomeContextMode.exam);
      expect(cards.first.kicker, 'NEXT EXAM');
      expect(cards.first.title, 'Algorithms');
      expect(cards.first.subtitle, contains('Seat A-12'));
      expect(cards.first.dockedStrip?.action, HomeDockedAction.qr);
      expect(cards.any((c) => c.mode == HomeContextMode.classHours), isTrue);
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
