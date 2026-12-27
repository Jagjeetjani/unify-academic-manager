import '../models/academic_models.dart';

/// RFC 5545 `.ics` generator for weekly Timetables and Exam Date Sheets.
class IcsExporter {
  const IcsExporter._();

  static const _dayToRrule = {
    'Mon': 'MO',
    'Tue': 'TU',
    'Wed': 'WE',
    'Thu': 'TH',
    'Fri': 'FR',
    'Sat': 'SA',
    'Sun': 'SU',
  };

  static const _dayToWeekday = {
    'Mon': DateTime.monday,
    'Tue': DateTime.tuesday,
    'Wed': DateTime.wednesday,
    'Thu': DateTime.thursday,
    'Fri': DateTime.friday,
    'Sat': DateTime.saturday,
    'Sun': DateTime.sunday,
  };

  static String exportTimetable(
    List<TimetableSlot> slots, {
    DateTime? anchorMonday,
    int weeks = 16,
  }) {
    final now = DateTime.now();
    final base = anchorMonday ??
        DateTime(now.year, now.month, now.day)
            .subtract(Duration(days: now.weekday - 1));
    final until = base.add(Duration(days: weeks * 7));
    final sb = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//CU Pulse//Academic Manager//EN')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('X-WR-CALNAME:CU Pulse Timetable');

    for (var i = 0; i < slots.length; i++) {
      final s = slots[i];
      final wd = _dayToWeekday[s.dayOfWeek] ?? DateTime.monday;
      final rruleDay = _dayToRrule[s.dayOfWeek] ?? 'MO';
      final dayDate = base.add(Duration(days: wd - 1));
      final start = _withHhMm(dayDate, s.startTime);
      final end = _withHhMm(dayDate, s.endTime);

      sb
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:cupulse-tt-$i-${s.subjectCode}@cupulse.local')
        ..writeln('DTSTAMP:${_fmtUtc(now)}')
        ..writeln('DTSTART:${_fmtLocal(start)}')
        ..writeln('DTEND:${_fmtLocal(end)}')
        ..writeln('RRULE:FREQ=WEEKLY;BYDAY=$rruleDay;UNTIL=${_fmtUtc(until)}')
        ..writeln('SUMMARY:${_esc("${s.subjectName} (${s.sessionTypeLabel})")}')
        ..writeln('LOCATION:${_esc(s.room)}')
        ..writeln('DESCRIPTION:${_esc("${s.subjectCode} • ${s.teacherName}")}')
        ..writeln('END:VEVENT');
    }
    sb.writeln('END:VCALENDAR');
    return sb.toString();
  }

  static String exportDateSheet(List<ExamScheduleEntry> exams) {
    final now = DateTime.now();
    final sb = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//CU Pulse//Exam Schedule//EN')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('X-WR-CALNAME:CU Pulse Exams');

    for (var i = 0; i < exams.length; i++) {
      final e = exams[i];
      final parsedDate = DateTime.tryParse(e.date) ?? now;
      final (start, end) = parseExamTimeSlot(parsedDate, e.timeSlot);
      sb
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:cupulse-exam-$i-${e.subjectCode}@cupulse.local')
        ..writeln('DTSTAMP:${_fmtUtc(now)}')
        ..writeln('DTSTART:${_fmtLocal(start)}')
        ..writeln('DTEND:${_fmtLocal(end)}')
        ..writeln('SUMMARY:${_esc("EXAM: ${e.subjectName} (${e.category})")}')
        ..writeln('LOCATION:${_esc("${e.room} Seat ${e.seatNo}".trim())}')
        ..writeln('DESCRIPTION:${_esc("${e.subjectCode} • ${e.timeSlot}")}')
        ..writeln('END:VEVENT');
    }
    sb.writeln('END:VCALENDAR');
    return sb.toString();
  }

  /// Parses common CUIMS exam timeSlot strings (12h or 24h ranges, or single start time).
  /// Falls back to `09:30–11:00` if unparseable.
  static (DateTime start, DateTime end) parseExamTimeSlot(
    DateTime date,
    String timeSlot,
  ) {
    final day = DateTime(date.year, date.month, date.day);
    final matches = RegExp(
      r'\b(\d{1,2}):(\d{2})(?:\s*(AM|PM|am|pm))?\b',
    ).allMatches(timeSlot).toList();
    if (matches.isEmpty) {
      final start = DateTime(day.year, day.month, day.day, 9, 30);
      return (start, start.add(const Duration(minutes: 90)));
    }

    (int h, int m)? parseMatch(RegExpMatch m) {
      var hour = int.tryParse(m.group(1) ?? '');
      final min = int.tryParse(m.group(2) ?? '');
      if (hour == null || min == null || min < 0 || min > 59) return null;
      final mer = m.group(3)?.toUpperCase();
      if (mer != null) {
        if (hour < 1 || hour > 12) return null;
        if (mer == 'PM' && hour != 12) hour += 12;
        if (mer == 'AM' && hour == 12) hour = 0;
      } else if (hour < 0 || hour > 23) {
        return null;
      }
      return (hour, min);
    }

    final first = parseMatch(matches.first);
    if (first == null) {
      final start = DateTime(day.year, day.month, day.day, 9, 30);
      return (start, start.add(const Duration(minutes: 90)));
    }
    final start = DateTime(day.year, day.month, day.day, first.$1, first.$2);
    if (matches.length >= 2) {
      final second = parseMatch(matches[1]);
      if (second != null) {
        final end = DateTime(day.year, day.month, day.day, second.$1, second.$2);
        if (end.isAfter(start)) return (start, end);
      }
    }
    return (start, start.add(const Duration(minutes: 90)));
  }

  static DateTime _withHhMm(DateTime day, String hhmm) {
    final parts = hhmm.split(':');
    final h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 9 : 9;
    final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 30 : 30;
    return DateTime(day.year, day.month, day.day, h, m);
  }

  static String _fmtLocal(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}T${d.hour.toString().padLeft(2, '0')}${d.minute.toString().padLeft(2, '0')}00';

  static String _fmtUtc(DateTime d) {
    final u = d.toUtc();
    return '${_fmtLocal(u)}Z';
  }

  static String _esc(String s) => s
      .replaceAll('\\', '\\\\')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,')
      .replaceAll('\n', '\\n');
}
