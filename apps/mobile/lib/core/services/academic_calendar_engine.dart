import 'dart:convert';

/// Category of an event inside the campus Academic Calendar JSON schema.
enum AcademicEventType {
  holiday,
  exam,
  workingSaturday,
  event;

  static AcademicEventType fromJsonValue(String? raw) =>
      switch ((raw ?? '').trim().toLowerCase()) {
        'holiday' => AcademicEventType.holiday,
        'exam' => AcademicEventType.exam,
        'working_saturday' || 'workingsaturday' =>
          AcademicEventType.workingSaturday,
        _ => AcademicEventType.event,
      };

  String toJsonValue() => switch (this) {
        AcademicEventType.holiday => 'holiday',
        AcademicEventType.exam => 'exam',
        AcademicEventType.workingSaturday => 'working_saturday',
        AcademicEventType.event => 'event',
      };

  String get displayLabel => switch (this) {
        AcademicEventType.holiday => 'Holiday',
        AcademicEventType.exam => 'Exam',
        AcademicEventType.workingSaturday => 'Working Sat',
        AcademicEventType.event => 'Event',
      };
}

/// Single event or multi-day window inside `academic_calendar.json`.
class AcademicCalendarEvent {
  const AcademicCalendarEvent({
    required this.id,
    required this.date,
    required this.title,
    required this.type,
    this.endDate,
    this.followsWeekday,
  });

  final String id;
  final DateTime date;
  final DateTime? endDate;
  final String title;
  final AcademicEventType type;

  /// Weekday index (`1 = Mon .. 5 = Fri`) followed on a `working_saturday`.
  final int? followsWeekday;

  DateTime get startDay => _dateOnly(date);
  DateTime get effectiveEndDay =>
      endDate != null && !_dateOnly(endDate!).isBefore(startDay)
          ? _dateOnly(endDate!)
          : startDay;

  bool get isMultiDay => effectiveEndDay.isAfter(startDay);

  bool get hasValidFollowsWeekday =>
      followsWeekday != null && followsWeekday! >= 1 && followsWeekday! <= 5;

  String? get followsWeekdayName => hasValidFollowsWeekday
      ? AcademicCalendarEngine.weekdayFullNames[followsWeekday! - 1]
      : null;

  String? get followsWeekdayShort => hasValidFollowsWeekday
      ? AcademicCalendarEngine.weekdayShortNames[followsWeekday! - 1]
      : null;

  bool occursOn(DateTime day) {
    final target = _dateOnly(day);
    return !target.isBefore(startDay) && !target.isAfter(effectiveEndDay);
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static DateTime? parseIsoDate(String? raw) {
    final clean = (raw ?? '').trim();
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(clean);
    if (m == null) return null;
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    if (y == null || mo == null || d == null) return null;
    final dt = DateTime(y, mo, d);
    if (dt.year != y || dt.month != mo || dt.day != d) return null;
    return dt;
  }

  static String formatIsoDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final mo = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$mo-$day';
  }

  factory AcademicCalendarEvent.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final title = json['title']?.toString().trim() ?? '';
    final date = parseIsoDate(json['date']?.toString());
    if (id.isEmpty || title.isEmpty || date == null) {
      throw const FormatException('Invalid AcademicCalendarEvent entry');
    }
    final type = AcademicEventType.fromJsonValue(json['type']?.toString());
    final endDate = json['endDate'] != null
        ? parseIsoDate(json['endDate']?.toString())
        : null;
    final rawFollows = json['followsWeekday'];
    int? follows;
    if (rawFollows is int) {
      follows = rawFollows;
    } else if (rawFollows is num) {
      follows = rawFollows.toInt();
    } else if (rawFollows is String && rawFollows.trim().isNotEmpty) {
      follows = int.tryParse(rawFollows.trim());
    }
    return AcademicCalendarEvent(
      id: id,
      date: date,
      endDate: endDate != null && !endDate.isBefore(date) ? endDate : null,
      title: title,
      type: type,
      followsWeekday: (follows != null && follows >= 1 && follows <= 5)
          ? follows
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': formatIsoDate(startDay),
        if (endDate != null) 'endDate': formatIsoDate(effectiveEndDay),
        'title': title,
        'type': type.toJsonValue(),
        if (followsWeekday != null) 'followsWeekday': followsWeekday,
      };
}

/// Full semester Academic Calendar document loaded from Remote Config, local
/// cache, or bundled `assets/academic_calendar.json`.
class AcademicCalendar {
  const AcademicCalendar({
    required this.semester,
    required this.session,
    required this.updatedAt,
    required this.events,
  });

  final String semester;
  final String session;
  final String updatedAt;
  final List<AcademicCalendarEvent> events;

  bool get isValid => events.isNotEmpty;

  factory AcademicCalendar.fromJson(Map<String, dynamic> json) {
    final rawEvents = json['events'];
    if (rawEvents is! List) {
      throw const FormatException('academic_calendar.json requires events list');
    }
    final parsed = <AcademicCalendarEvent>[];
    for (final entry in rawEvents) {
      if (entry is Map) {
        try {
          parsed.add(
            AcademicCalendarEvent.fromJson(
              Map<String, dynamic>.from(
                entry.map((k, v) => MapEntry(k.toString(), v)),
              ),
            ),
          );
        } catch (_) {
          // Skip individual malformed rows so valid events remain usable.
        }
      }
    }
    parsed.sort((a, b) {
      final cmp = a.startDay.compareTo(b.startDay);
      if (cmp != 0) return cmp;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return AcademicCalendar(
      semester: json['semester']?.toString().trim() ?? '',
      session: json['session']?.toString().trim() ?? '',
      updatedAt: json['updatedAt']?.toString().trim() ?? '',
      events: parsed,
    );
  }

  static AcademicCalendar? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final cal = AcademicCalendar.fromJson(
          Map<String, dynamic>.from(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          ),
        );
        return cal.isValid ? cal : null;
      }
    } catch (_) {}
    return null;
  }

  Map<String, dynamic> toJson() => {
        'semester': semester,
        'session': session,
        'updatedAt': updatedAt,
        'events': [for (final e in events) e.toJson()],
      };
}

class UpcomingHolidayInfo {
  const UpcomingHolidayInfo({
    required this.event,
    required this.daysRemaining,
    required this.isLongWeekend,
  });

  final AcademicCalendarEvent event;
  final int daysRemaining;
  final bool isLongWeekend;

  bool get isToday => daysRemaining == 0;
}

class UpcomingExamInfo {
  const UpcomingExamInfo({
    required this.event,
    required this.daysRemaining,
    required this.isOngoing,
  });

  final AcademicCalendarEvent event;
  final int daysRemaining;
  final bool isOngoing;

  bool get isToday => daysRemaining == 0;
}

/// Pure-Dart calendar intelligence engine for holiday detection,
/// working-Saturday timetable swaps, long-weekend detection, and countdowns.
class AcademicCalendarEngine {
  const AcademicCalendarEngine(this.calendar);

  final AcademicCalendar? calendar;

  static const List<String> weekdayShortNames = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static const List<String> weekdayFullNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  List<AcademicCalendarEvent> get events => calendar?.events ?? const [];

  /// DST-safe integer day difference (`target - base`).
  static int calendarDaysBetween(DateTime base, DateTime target) {
    final a = DateTime.utc(base.year, base.month, base.day);
    final b = DateTime.utc(target.year, target.month, target.day);
    return b.difference(a).inDays;
  }

  /// Returns the campus holiday falling on [date], or `null` if none.
  AcademicCalendarEvent? holidayOn(DateTime date) {
    for (final e in events) {
      if (e.type == AcademicEventType.holiday && e.occursOn(date)) {
        return e;
      }
    }
    return null;
  }

  /// Returns the working-Saturday override on [date] (with valid weekday `1..5`).
  AcademicCalendarEvent? workingSaturdayFor(DateTime date) {
    for (final e in events) {
      if (e.type == AcademicEventType.workingSaturday &&
          e.hasValidFollowsWeekday &&
          e.occursOn(date)) {
        return e;
      }
    }
    return null;
  }

  /// Resolves which weekday's timetable applies on [date]:
  /// - `null` on campus holidays (no regular classes).
  /// - `followsWeekday` (`1=Mon..5=Fri`) on working Saturdays.
  /// - `date.weekday` (`1..7`) otherwise.
  int? effectiveTimetableWeekday(DateTime date) {
    if (holidayOn(date) != null) return null;
    final ws = workingSaturdayFor(date);
    if (ws != null && ws.hasValidFollowsWeekday) {
      return ws.followsWeekday;
    }
    return date.weekday;
  }

  /// True when a holiday falls on Fri/Mon or is adjacent to Sat/Sun or another holiday.
  bool isLongWeekendFor(AcademicCalendarEvent holiday) {
    if (holiday.type != AcademicEventType.holiday) return false;
    final start = holiday.startDay;
    final end = holiday.effectiveEndDay;

    // Check every day covered by the holiday (single or multi-day).
    var cursor = start;
    while (!cursor.isAfter(end)) {
      if (cursor.weekday == DateTime.friday ||
          cursor.weekday == DateTime.monday) {
        return true;
      }
      cursor = cursor.add(const Duration(days: 1));
    }

    final prev = DateTime(start.year, start.month, start.day - 1);
    final next = DateTime(end.year, end.month, end.day + 1);
    if (prev.weekday == DateTime.saturday ||
        prev.weekday == DateTime.sunday ||
        next.weekday == DateTime.saturday ||
        next.weekday == DateTime.sunday) {
      return true;
    }
    if (holidayOn(prev) != null || holidayOn(next) != null) {
      return true;
    }
    return false;
  }

  /// Returns the next upcoming (or currently active) campus holiday.
  UpcomingHolidayInfo? nextHoliday(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    AcademicCalendarEvent? best;
    for (final e in events) {
      if (e.type != AcademicEventType.holiday) continue;
      if (e.effectiveEndDay.isBefore(today)) continue;
      if (best == null || e.startDay.isBefore(best.startDay)) {
        best = e;
      }
    }
    if (best == null) return null;
    final diff = best.occursOn(today)
        ? 0
        : calendarDaysBetween(today, best.startDay);
    return UpcomingHolidayInfo(
      event: best,
      daysRemaining: diff < 0 ? 0 : diff,
      isLongWeekend: isLongWeekendFor(best),
    );
  }

  /// Returns the next upcoming (or currently ongoing) exam window.
  UpcomingExamInfo? nextExam(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    AcademicCalendarEvent? best;
    for (final e in events) {
      if (e.type != AcademicEventType.exam) continue;
      if (e.effectiveEndDay.isBefore(today)) continue;
      if (best == null || e.startDay.isBefore(best.startDay)) {
        best = e;
      }
    }
    if (best == null) return null;
    final ongoing = best.occursOn(today);
    final diff = ongoing ? 0 : calendarDaysBetween(today, best.startDay);
    return UpcomingExamInfo(
      event: best,
      daysRemaining: diff < 0 ? 0 : diff,
      isOngoing: ongoing,
    );
  }

  /// Relative day distance from [now] to [event]:
  /// `0` if today or ongoing, positive if upcoming, negative if passed.
  static int daysUntilEvent(AcademicCalendarEvent event, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    if (event.occursOn(today)) return 0;
    if (event.startDay.isAfter(today)) {
      return calendarDaysBetween(today, event.startDay);
    }
    return calendarDaysBetween(today, event.effectiveEndDay);
  }
}
