import 'package:cu_pulse/features/timetable/timetable_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:portal_engine/portal_engine.dart';

void main() {
  group('timetable_helpers formatting', () {
    test('formatClassTime defaults to 12h and supports 24h mode', () {
      expect(formatClassTime('09:30', use24Hour: false), '9:30 AM');
      expect(formatClassTime('13:40', use24Hour: false), '1:40 PM');
      expect(formatClassTime('12:30', use24Hour: false), '12:30 PM');
      expect(formatClassTime('00:15', use24Hour: false), '12:15 AM');
      expect(
        formatClassTime('13:40', use24Hour: false, includePeriod: false),
        '1:40',
      );
      expect(formatClassTime('13:40', use24Hour: true), '13:40');
      expect(formatClassTime('09:30', use24Hour: true), '09:30');
      expect(
        formatTimeRange('13:40', '14:30', use24Hour: false),
        '1:40 PM – 2:30 PM',
      );
      expect(
        formatTimeRange('13:40', '14:30', use24Hour: true),
        '13:40 – 14:30',
      );
    });

    test('formatRoomLabel, extractBlockCode & formatGroupLabel clean CUIMS tokens', () {
      expect(formatRoomLabel('Room Block-C1-208-A'), 'C1-208-A');
      expect(formatRoomLabel('Block-B1-304'), 'B1-304');
      expect(formatRoomLabel('Room 105'), '105');
      expect(formatRoomLabel(''), 'TBA');

      expect(extractBlockCode('Room Block-C1-208-A'), 'C1');
      expect(extractBlockCode('C3-Lab2'), 'C3');
      expect(extractBlockCode('TBA'), isNull);

      expect(formatGroupLabel('B'), 'Grp B');
      expect(formatGroupLabel('G1'), 'Grp G1');
      expect(formatGroupLabel('GP-All'), 'All');
      expect(formatGroupLabel('All'), 'All');
    });
  });

  group('mergeConsecutiveSlots', () {
    test('merges consecutive identical labs and keeps distinct rooms/types separate', () {
      const slots = [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '13:30',
          endTime: '14:20',
          subjectCode: '23CSP-101',
          subjectName: 'Algorithms Lab',
          room: 'Room Block-C3-201',
          teacherName: 'Faculty A',
          group: 'G1',
          sessionType: 'P',
        ),
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '14:20',
          endTime: '15:10',
          subjectCode: '23CSP-101',
          subjectName: 'Algorithms Lab',
          room: 'C3-201',
          teacherName: 'Faculty A',
          group: 'G1',
          sessionType: 'P',
        ),
        // Same subject but different room — must NOT merge
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '15:10',
          endTime: '16:00',
          subjectCode: '23CSP-101',
          subjectName: 'Algorithms Lab',
          room: 'C3-205',
          teacherName: 'Faculty A',
          group: 'G1',
          sessionType: 'P',
        ),
        // Same subject & room but different type — must NOT merge
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '16:00',
          endTime: '16:50',
          subjectCode: '23CSP-101',
          subjectName: 'Algorithms Lab',
          room: 'C3-205',
          teacherName: 'Faculty A',
          group: 'G1',
          sessionType: 'L',
        ),
      ];

      final merged = mergeConsecutiveSlots(slots);
      expect(merged.length, 3);
      expect(merged[0].slotCount, 2);
      expect(merged[0].startTime, '13:30');
      expect(merged[0].endTime, '15:10');
      expect(merged[1].slotCount, 1);
      expect(merged[2].slotCount, 1);
    });
  });

  group('computeBunkImpact', () {
    test('simulates slotCount = 2 merged lab accurately', () {
      const subject = SubjectAttendance(
        subjectCode: '23CSP-101',
        subjectName: 'Algorithms Lab',
        delivered: 20,
        attended: 16, // 80.0%
        type: 'P',
      );
      final impact = computeBunkImpact(
        subject: subject,
        slotCount: 2,
        targetPercent: 75.0,
      );
      expect(impact.currentPercentage, closeTo(80.0, 0.01));
      // Skipping 2 classes -> 16 / 22 = 72.73% (< 75%)
      expect(impact.afterSkipPercentage, closeTo(72.727, 0.01));
      expect(impact.isSafeToSkip, isFalse);
      expect(impact.mustAttendAfterSkip, 2); // 18/24 = 75.0%
      // Attending 2 classes -> 18 / 22 = 81.82%
      expect(impact.afterAttendPercentage, closeTo(81.818, 0.01));
    });
  });
}
