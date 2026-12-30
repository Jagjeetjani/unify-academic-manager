import 'package:cu_pulse/core/services/notification_service.dart';
import 'package:cu_pulse/features/campus/datesheet_helpers.dart';
import 'package:cu_pulse/features/dashboard/home_context_resolver.dart';
import 'package:cu_pulse/features/mess/mess_menu_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart' hide DayMessMenu;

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

    test('prioritizes live Class over active Meal with smart overlapping Lunch footer', () {
      const menu = WeeklyMessMenu(
        version: 1,
        days: {
          'monday': DayMessMenu(
            lunch: MealMenuItem(
              unified: 'Rajma, Steamed Rice, Roti, Salad, Curd',
            ),
          ),
        },
      );
      final cards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 12, 15), // Mon 12:15 PM (inside class & lunch)
        timetableEntries: timetable,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: true,
        messMenu: menu,
      );

      expect(cards.length, 2);
      expect(cards[0].mode, HomeContextMode.classHours);
      expect(cards[0].kicker, 'LIVE');
      expect(cards[0].title, 'Algorithms');
      expect(cards[0].rightBadgeLabel, "70% · Don't miss");
      expect(cards[0].progress, closeTo(0.30, 0.05));
      expect(
        cards[0].dockedStrip?.text,
        'Next · Lunch (Ends 2:30 PM) · Rajma, Steamed Rice, Roti',
      );
      expect(cards[0].dockedStrip?.action, HomeDockedAction.qr);
      expect(cards[1].mode, HomeContextMode.meal);
      expect(cards[1].kicker, 'LUNCH LIVE');
    });

    test('swaps back-to-back live class into footer at <= 10m and not at 11m', () {
      const backToBack = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '11:10',
          endTime: '12:00',
          subjectCode: '23CST-101',
          subjectName: 'Algorithms',
          room: 'C1-201',
          sessionType: 'L',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '12:00',
          endTime: '12:50',
          subjectCode: '23CST-102',
          subjectName: 'Databases',
          room: 'C2-104',
          sessionType: 'L',
        ),
      ];

      // 11m before next class -> NO swap
      final at11m = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 11, 49),
        timetableEntries: backToBack,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: false,
      );
      expect(at11m.first.kicker, 'LIVE');
      expect(at11m.first.title, 'Algorithms');
      expect(at11m.first.badgeLabel, '11m left');
      expect(at11m.first.dockedStrip?.text, 'Next · 12:00 PM · Databases');
      expect(at11m.first.dockedStrip?.showLiveDot, isFalse);

      // 10m before next class -> SWAPPED
      final at10m = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 11, 50),
        timetableEntries: backToBack,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: false,
      );
      expect(at10m.first.kicker, 'UP NEXT');
      expect(at10m.first.badgeLabel, 'IN 10m');
      expect(at10m.first.title, 'Databases');
      expect(at10m.first.progress, isNull);
      expect(at10m.first.dockedStrip?.text, 'Live now · Algorithms · 10m left');
      expect(at10m.first.dockedStrip?.showLiveDot, isTrue);

      // 4m before next class -> SWAPPED
      final at4m = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 11, 56),
        timetableEntries: backToBack,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: false,
      );
      expect(at4m.first.kicker, 'UP NEXT');
      expect(at4m.first.badgeLabel, 'IN 4m');
      expect(at4m.first.dockedStrip?.text, 'Live now · Algorithms · 4m left');
      expect(at4m.first.dockedStrip?.showLiveDot, isTrue);
    });

    test('handles 50m break footer for Day Scholar vs Hosteller (with & without overlapping mess)', () {
      const lunchGap = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '12:00',
          endTime: '12:50',
          subjectCode: '23CST-101',
          subjectName: 'Algorithms',
          room: 'C1-201',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '13:40',
          endTime: '14:30',
          subjectCode: '23CST-102',
          subjectName: 'Databases',
          room: 'C2-104',
        ),
      ];
      const menu = WeeklyMessMenu(
        version: 1,
        days: {
          'monday': DayMessMenu(
            lunch: MealMenuItem(unified: 'Dal Makhani, Jeera Rice, Roti, Salad'),
          ),
        },
      );

      // Day Scholar sees break duration & range even during Lunch hours
      final dayScholar = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 12, 20),
        timetableEntries: lunchGap,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'dayScholar'),
        hasHostelMess: true,
        messMenu: menu,
      );
      expect(
        dayScholar.first.dockedStrip?.text,
        'Next · 50m break · 12:50 – 1:40 PM',
      );
      expect(dayScholar.any((c) => c.mode == HomeContextMode.meal), isFalse);

      // Hosteller sees overlapping Lunch + preview dishes
      final hostellerLunch = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 12, 20),
        timetableEntries: lunchGap,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'boys'),
        hasHostelMess: true,
        messMenu: menu,
      );
      expect(
        hostellerLunch.first.dockedStrip?.text,
        'Next · Lunch (Ends 2:30 PM) · Dal Makhani, Jeera Rice, Roti',
      );

      // Hosteller during morning break (10:20 – 11:10 AM, no mess open) sees break
      const morningGap = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '09:30',
          endTime: '10:20',
          subjectCode: '23CST-101',
          subjectName: 'Algorithms',
          room: 'C1-201',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '11:10',
          endTime: '12:00',
          subjectCode: '23CST-102',
          subjectName: 'Databases',
          room: 'C2-104',
        ),
      ];
      final hostellerNoMess = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 9, 50),
        timetableEntries: morningGap,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'boys'),
        hasHostelMess: true,
        messMenu: menu,
      );
      expect(
        hostellerNoMess.first.dockedStrip?.text,
        'Next · 50m break · 10:20 – 11:10 AM',
      );
    });

    test('orders Live Mess vs Next Class across break threshold (39m -> 10m -> 5m) and after last class', () {
      const breakSchedule = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '13:40',
          endTime: '14:30',
          subjectCode: '23CST-102',
          subjectName: 'Databases',
          room: 'C2-104',
        ),
        TimetableSlot(
          dayOfWeek: 'Tue',
          startTime: '09:30',
          endTime: '10:20',
          subjectCode: '23CST-101',
          subjectName: 'Algorithms',
          room: 'C1-201',
        ),
      ];

      // 39m before next class during Lunch -> Mess 1, Class 2
      final at39m = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 13, 1),
        timetableEntries: breakSchedule,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'boys'),
        hasHostelMess: true,
      );
      expect(at39m.map((c) => c.cardId).toList(), ['meal', 'class']);
      expect(at39m[0].kicker, 'LUNCH LIVE');
      expect(at39m[1].kicker, 'UP NEXT');

      // 10m before next class during Lunch -> Class 1, Mess 2
      final at10m = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 13, 30),
        timetableEntries: breakSchedule,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'boys'),
        hasHostelMess: true,
      );
      expect(at10m.map((c) => c.cardId).toList(), ['class', 'meal']);
      expect(at10m[0].badgeLabel, 'IN 10m');

      // 5m before next class during Lunch -> Class 1, Mess 2
      final at5m = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 13, 35),
        timetableEntries: breakSchedule,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'boys'),
        hasHostelMess: true,
      );
      expect(at5m.map((c) => c.cardId).toList(), ['class', 'meal']);
      expect(at5m[0].badgeLabel, 'IN 5m');

      // After last class while Snacks is live (4:45 PM) -> Mess 1, Tomorrow 2
      final afterLast = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 16, 45),
        timetableEntries: breakSchedule,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: const AppPreferences(stayMode: 'boys'),
        hasHostelMess: true,
      );
      expect(afterLast.map((c) => c.cardId).toList(), ['meal', 'dayBrief']);
      expect(afterLast[0].kicker, 'SNACKS LIVE');
      expect(afterLast[1].kicker, 'ALL DONE FOR TODAY');
    });

    test('omits (N slots) suffix from UP NEXT footer for merged lab blocks', () {
      const mergedLab = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '10:00',
          endTime: '10:50',
          subjectCode: '23CST-101',
          subjectName: 'Algorithms',
          room: 'C1-201',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '10:50',
          endTime: '11:40',
          subjectCode: '23CSL-102',
          subjectName: 'Database Lab',
          room: 'C2-LAB',
          sessionType: 'P',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '11:40',
          endTime: '12:30',
          subjectCode: '23CSL-102',
          subjectName: 'Database Lab',
          room: 'C2-LAB',
          sessionType: 'P',
        ),
      ];
      final cards = HomeContextResolver.resolve(
        now: DateTime(2026, 12, 28, 9, 30),
        timetableEntries: mergedLab,
        attendanceSubjects: attendance,
        datesheetEntries: const [],
        prefs: prefs,
        hasHostelMess: false,
      );
      expect(cards.first.kicker, 'UP NEXT');
      expect(cards.first.dockedStrip?.text, 'Next · 10:50 AM · Database Lab');
      expect(cards.first.dockedStrip?.text, isNot(contains('slots')));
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
