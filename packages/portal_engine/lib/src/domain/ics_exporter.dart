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

  static const _monthNames = <String, int>{
    'jan': 1,
    'january': 1,
    'feb': 2,
    'february': 2,
    'mar': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'may': 5,
    'jun': 6,
    'june': 6,
    'jul': 7,
    'july': 7,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'dec': 12,
    'december': 12,
  };

  /// Parses CUIMS exam dates (`"10 Dec 2026"`, `"08 Dec\n2026"`,
  /// `"28 November 2026"`, `dd-MM-yyyy`, `dd/MM/yyyy`, ISO `yyyy-MM-dd`)
  /// and rejects calendar rollovers such as `"31 Feb 2026"`.
  static DateTime? parseExamDate(String raw) {
    final clean = raw
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty ||
        clean.toUpperCase() == 'TBA' ||
        clean == '-' ||
        clean == '--') {
      return null;
    }
    DateTime? strictDate(int y, int mo, int d) {
      if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
      final dt = DateTime(y, mo, d);
      if (dt.year != y || dt.month != mo || dt.day != d) return null;
      return dt;
    }

    final isoMatch = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(clean);
    if (isoMatch != null) {
      final y = int.tryParse(isoMatch.group(1)!);
      final mo = int.tryParse(isoMatch.group(2)!);
      final d = int.tryParse(isoMatch.group(3)!);
      if (y != null && mo != null && d != null) return strictDate(y, mo, d);
    }

    final textMonth = RegExp(
      r'^(\d{1,2})[\s\-/]+([A-Za-z]{3,9})[\s,\-/]+(\d{4})$',
      caseSensitive: false,
    ).firstMatch(clean);
    if (textMonth != null) {
      final d = int.tryParse(textMonth.group(1)!);
      final mo = _monthNames[textMonth.group(2)!.toLowerCase()];
      final y = int.tryParse(textMonth.group(3)!);
      if (y != null && mo != null && d != null) return strictDate(y, mo, d);
    }

    final numeric = RegExp(r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})$').firstMatch(clean);
    if (numeric != null) {
      final d = int.tryParse(numeric.group(1)!);
      final mo = int.tryParse(numeric.group(2)!);
      final y = int.tryParse(numeric.group(3)!);
      if (y != null && mo != null && d != null) return strictDate(y, mo, d);
    }
    return null;
  }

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
      ..writeln('PRODID:-//Unify//Academic Manager//EN')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('X-WR-CALNAME:Unify Timetable');

    for (var i = 0; i < slots.length; i++) {
      final s = slots[i];
      final wd = _dayToWeekday[s.dayOfWeek] ?? DateTime.monday;
      final rruleDay = _dayToRrule[s.dayOfWeek] ?? 'MO';
      final dayDate = base.add(Duration(days: wd - 1));
      final start = _withHhMm(dayDate, s.startTime);
      final end = _withHhMm(dayDate, s.endTime);

      sb
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:unify-tt-$i-${s.subjectCode}@unify.local')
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

  static String _formatBlock(String rawVenue) {
    final clean = rawVenue
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty || clean == '-') return '';
    final blockMatch = RegExp(
      r'block\s*(?:no\.?)?\s*[-:]?\s*([A-Za-z0-9-]+)',
      caseSensitive: false,
    ).firstMatch(clean);
    if (blockMatch != null) {
      final id = blockMatch.group(1)!.replaceAll(RegExp(r'[,.)]+$'), '');
      if (id.isNotEmpty) return 'Block ${id.toUpperCase()}';
    }
    if (RegExp(r'^[A-Za-z]{1,2}-?\d{1,2}[A-Za-z]?$').hasMatch(clean)) {
      return 'Block ${clean.toUpperCase()}';
    }
    final low = clean.toLowerCase();
    if (low == 'online-cbt' ||
        low == 'online exam link' ||
        low == 'online' ||
        low == 'cbt') {
      return '';
    }
    return clean;
  }

  static String _formatSlot(String rawSlot) {
    final clean = rawSlot
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty ||
        clean == '-' ||
        clean == '--' ||
        clean.toLowerCase() == 'na' ||
        clean.toLowerCase() == 'n/a') {
      return '';
    }
    return clean.toLowerCase().startsWith('slot ') ? clean : 'Slot $clean';
  }

  static String _normCode(String code) =>
      code.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

  /// Exports exam schedule entries into RFC 5545 `.ics`.
  ///
  /// [resolvedLocations] optionally maps normalized subject codes (e.g. `25CSH208`)
  /// to `(block, roomLabel)` overrides derived from `Important Message` matching.
  static String exportDateSheet(
    List<ExamScheduleEntry> exams, {
    Map<String, ({String block, String roomLabel})>? resolvedLocations,
  }) {
    final now = DateTime.now();
    final sb = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//Unify//Exam Schedule//EN')
      ..writeln('CALSCALE:GREGORIAN')
      ..writeln('X-WR-CALNAME:Unify Exams');

    for (var i = 0; i < exams.length; i++) {
      final e = exams[i];
      final parsedDate = parseExamDate(e.date);
      if (parsedDate == null) continue;
      final (start, end) = parseExamTimeSlot(parsedDate, e.timeSlot);
      final override = resolvedLocations?[_normCode(e.subjectCode)];
      final blockLabel = (override != null && override.block.trim().isNotEmpty)
          ? override.block.trim()
          : _formatBlock(e.room);
      final roomLabel = (override != null && override.roomLabel.trim().isNotEmpty)
          ? override.roomLabel.trim()
          : 'Room: TBA';
      final slotLabel = _formatSlot(e.seatNo);
      final stageLabel = e.category.trim();
      final location = [
        if (blockLabel.isNotEmpty) blockLabel,
        roomLabel,
      ].join(' · ');
      final summary = stageLabel.isNotEmpty
          ? '$stageLabel: ${e.subjectName}'
          : 'EXAM: ${e.subjectName}';
      final descParts = [
        if (e.subjectCode.trim().isNotEmpty) e.subjectCode.trim(),
        if (stageLabel.isNotEmpty) stageLabel,
        if (slotLabel.isNotEmpty) slotLabel,
        if (e.timeSlot.trim().isNotEmpty) e.timeSlot.trim(),
      ];

      sb
        ..writeln('BEGIN:VEVENT')
        ..writeln('UID:unify-exam-$i-${_normCode(e.subjectCode)}@unify.local')
        ..writeln('DTSTAMP:${_fmtUtc(now)}')
        ..writeln('DTSTART:${_fmtLocal(start)}')
        ..writeln('DTEND:${_fmtLocal(end)}')
        ..writeln('SUMMARY:${_esc(summary)}')
        ..writeln('LOCATION:${_esc(location)}')
        ..writeln('DESCRIPTION:${_esc(descParts.join(' · '))}')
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
