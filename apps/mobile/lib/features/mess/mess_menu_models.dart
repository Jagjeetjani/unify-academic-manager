/// Pure-Dart models & helpers for Unify's weekly Hostel Mess menu.
///
/// Every meal supports both:
/// - A unified string: `"Aloo Paratha, Curd, Tea"`
/// - A split object: `{ "boys": "Samosa, Tea", "girls": "Bread Pakora, Tea" }`
///
/// Split objects with only one non-empty side or identical Boys/Girls text
/// automatically collapse into a unified single-line meal (`isSplit == false`).
class MessMealTiming {
  const MessMealTiming({
    required this.start,
    required this.end,
  });

  /// 24-hour `HH:mm` start time (e.g. `'07:30'`).
  final String start;

  /// 24-hour `HH:mm` end time (e.g. `'09:30'`).
  final String end;

  int? get startMinutes => _parseHhMm(start);
  int? get endMinutes => _parseHhMm(end);

  bool get isValid =>
      startMinutes != null && endMinutes != null && endMinutes! > startMinutes!;

  static int? _parseHhMm(String raw) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (m == null) return null;
    final h = int.tryParse(m.group(1)!);
    final min = int.tryParse(m.group(2)!);
    if (h == null || min == null || h < 0 || h > 23 || min < 0 || min > 59) {
      return null;
    }
    return h * 60 + min;
  }

  factory MessMealTiming.fromJson(Map<dynamic, dynamic> json) => MessMealTiming(
        start: (json['start'] ?? '').toString().trim(),
        end: (json['end'] ?? '').toString().trim(),
      );

  Map<String, String> toJson() => {'start': start, 'end': end};
}

class MealMenuItem {
  const MealMenuItem({
    this.unified,
    this.boys,
    this.girls,
  });

  final String? unified;
  final String? boys;
  final String? girls;

  /// True strictly when both `boys` and `girls` are non-empty and distinct
  /// (case-insensitive trimmed comparison).
  bool get isSplit {
    final b = boys?.trim() ?? '';
    final g = girls?.trim() ?? '';
    if (b.isEmpty || g.isEmpty) return false;
    return b.toLowerCase() != g.toLowerCase();
  }

  bool get isEmpty {
    if (isSplit) return false;
    final u = unified?.trim() ?? '';
    final b = boys?.trim() ?? '';
    final g = girls?.trim() ?? '';
    return u.isEmpty && b.isEmpty && g.isEmpty;
  }

  bool get isNotEmpty => !isEmpty;

  String get singleLineSummary {
    if (isSplit) return 'Boys: ${boys!.trim()} · Girls: ${girls!.trim()}';
    final u = unified?.trim() ?? '';
    if (u.isNotEmpty) return u;
    final b = boys?.trim() ?? '';
    if (b.isNotEmpty) return b;
    return girls?.trim() ?? '';
  }

  factory MealMenuItem.fromJson(dynamic raw) {
    if (raw == null) return const MealMenuItem();
    if (raw is String) {
      final clean = raw.trim();
      return clean.isEmpty
          ? const MealMenuItem()
          : MealMenuItem(unified: clean);
    }
    if (raw is Map) {
      final b = (raw['boys'] ?? raw['Boys'] ?? '').toString().trim();
      final g = (raw['girls'] ?? raw['Girls'] ?? '').toString().trim();
      if (b.isNotEmpty && g.isNotEmpty) {
        if (b.toLowerCase() == g.toLowerCase()) {
          return MealMenuItem(unified: b);
        }
        return MealMenuItem(boys: b, girls: g);
      }
      if (b.isNotEmpty) return MealMenuItem(unified: b);
      if (g.isNotEmpty) return MealMenuItem(unified: g);
      final fallback =
          (raw['unified'] ?? raw['all'] ?? raw['default'] ?? '').toString().trim();
      if (fallback.isNotEmpty) return MealMenuItem(unified: fallback);
    }
    return const MealMenuItem();
  }

  dynamic toJson() {
    if (isSplit) return {'boys': boys!.trim(), 'girls': girls!.trim()};
    return unified?.trim() ?? '';
  }
}

class DayMessMenu {
  const DayMessMenu({
    this.breakfast = const MealMenuItem(),
    this.lunch = const MealMenuItem(),
    this.snacks = const MealMenuItem(),
    this.dinner = const MealMenuItem(),
  });

  final MealMenuItem breakfast;
  final MealMenuItem lunch;
  final MealMenuItem snacks;
  final MealMenuItem dinner;

  bool get hasAnyMeal =>
      breakfast.isNotEmpty ||
      lunch.isNotEmpty ||
      snacks.isNotEmpty ||
      dinner.isNotEmpty;

  MealMenuItem mealByKey(String mealKey) => switch (mealKey.trim().toLowerCase()) {
        'breakfast' => breakfast,
        'lunch' => lunch,
        'snacks' || 'evening snacks' => snacks,
        'dinner' => dinner,
        _ => const MealMenuItem(),
      };

  factory DayMessMenu.fromJson(Map<dynamic, dynamic> json) => DayMessMenu(
        breakfast: MealMenuItem.fromJson(json['breakfast'] ?? json['Breakfast']),
        lunch: MealMenuItem.fromJson(json['lunch'] ?? json['Lunch']),
        snacks: MealMenuItem.fromJson(json['snacks'] ?? json['Snacks']),
        dinner: MealMenuItem.fromJson(json['dinner'] ?? json['Dinner']),
      );

  Map<String, dynamic> toJson() => {
        'breakfast': breakfast.toJson(),
        'lunch': lunch.toJson(),
        'snacks': snacks.toJson(),
        'dinner': dinner.toJson(),
      };
}

class WeeklyMessMenu {
  const WeeklyMessMenu({
    this.version = 1,
    this.weekOf = '',
    this.updatedAt = '',
    this.notice = '',
    this.timings = const {},
    this.weekendTimings = const {},
    this.days = const {},
  });

  final int version;
  final String weekOf;
  final String updatedAt;
  final String notice;
  final Map<String, MessMealTiming> timings;
  final Map<String, MessMealTiming> weekendTimings;
  final Map<String, DayMessMenu> days;

  static const weekdayKeys = <String>[
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  bool get isValid => days.values.any((d) => d.hasAnyMeal);

  DayMessMenu? dayForKey(String key) => days[key.trim().toLowerCase()];

  DayMessMenu? dayForDate(DateTime date) =>
      days[weekdayKeys[(date.weekday - 1).clamp(0, 6)]];

  /// Returns configured `(startMin, endMin)` for [mealKey] on [weekdayIndex]
  /// (`0 = Mon .. 6 = Sun`), preferring `weekendTimings` for Sat/Sun when set.
  MessMealTiming? timingForDay(String mealKey, int weekdayIndex) {
    final key = mealKey.trim().toLowerCase();
    final isWeekend = weekdayIndex >= 5;
    if (isWeekend) {
      final wt = weekendTimings[key];
      if (wt != null && wt.isValid) return wt;
    }
    final t = timings[key];
    if (t != null && t.isValid) return t;
    return null;
  }

  static Map<String, MessMealTiming> _parseTimingsMap(dynamic raw) {
    final out = <String, MessMealTiming>{};
    if (raw is! Map) return out;
    for (final entry in raw.entries) {
      final key = entry.key.toString().trim().toLowerCase();
      if (entry.value is Map) {
        final parsed = MessMealTiming.fromJson(entry.value as Map);
        if (parsed.isValid) out[key] = parsed;
      }
    }
    return out;
  }

  factory WeeklyMessMenu.fromJson(Map<String, dynamic> json) {
    Map<dynamic, dynamic>? rawDays;
    if (json['days'] is Map) {
      rawDays = json['days'] as Map;
    } else if (json['menus'] is Map) {
      final menus = json['menus'] as Map;
      final def = menus['default'];
      if (def is Map) {
        rawDays = def['days'] is Map ? def['days'] as Map : def;
      }
    }

    final parsedDays = <String, DayMessMenu>{};
    if (rawDays != null) {
      for (final entry in rawDays.entries) {
        final key = entry.key.toString().trim().toLowerCase();
        if (!weekdayKeys.contains(key)) continue;
        if (entry.value is Map) {
          final day = DayMessMenu.fromJson(entry.value as Map);
          if (day.hasAnyMeal) {
            parsedDays[key] = day;
          }
        }
      }
    }

    return WeeklyMessMenu(
      version: (json['version'] as num?)?.toInt() ?? 1,
      weekOf: json['weekOf']?.toString().trim() ?? '',
      updatedAt: json['updatedAt']?.toString().trim() ?? '',
      notice: json['notice']?.toString().trim() ?? '',
      timings: _parseTimingsMap(json['timings']),
      weekendTimings: _parseTimingsMap(json['weekendTimings']),
      days: parsedDays,
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'weekOf': weekOf,
        'updatedAt': updatedAt,
        if (notice.isNotEmpty) 'notice': notice,
        if (timings.isNotEmpty)
          'timings': timings.map((k, v) => MapEntry(k, v.toJson())),
        if (weekendTimings.isNotEmpty)
          'weekendTimings':
              weekendTimings.map((k, v) => MapEntry(k, v.toJson())),
        'days': days.map((k, v) => MapEntry(k, v.toJson())),
      };
}

/// Resolves the dish item for a given weekday and meal (`breakfast`, `lunch`,
/// `snacks`, `dinner`), returning `null` if unavailable or empty.
MealMenuItem? resolveMealItem(
  WeeklyMessMenu? menu,
  DateTime now,
  String mealKey,
) {
  if (menu == null) return null;
  final day = menu.dayForDate(now);
  if (day == null) return null;
  final item = day.mealByKey(mealKey);
  return item.isNotEmpty ? item : null;
}

/// Formats an ISO week-start date (e.g. `"2026-12-28"`) cleanly as `"Week of 28 Dec"`.
String formatFriendlyWeekOf(String raw) {
  final clean = raw.trim();
  if (clean.isEmpty) return '';
  final parsed = DateTime.tryParse(clean);
  if (parsed == null) return 'Week of $clean';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return 'Week of ${parsed.day} ${months[parsed.month - 1]}';
}

/// Returns `true` when [fetchedAtIso] parses cleanly and is younger than [ttl].
bool isMessMenuCacheFresh(
  String fetchedAtIso, {
  DateTime? now,
  Duration ttl = const Duration(hours: 6),
}) {
  final raw = fetchedAtIso.trim();
  if (raw.isEmpty) return false;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return false;
  final refNow = now ?? DateTime.now();
  final age = refNow.difference(parsed);
  return !age.isNegative && age < ttl;
}
