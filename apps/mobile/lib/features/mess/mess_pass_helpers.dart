import '../timetable/timetable_helpers.dart';
import 'mess_menu_models.dart';

class MealWindowStatus {
  const MealWindowStatus({
    required this.isActive,
    required this.mealName,
    required this.windowLabel,
    required this.displayText,
    required this.remainingMinutes,
    required this.remainingLabel,
    required this.progress,
    required this.endTimeLabel,
    required this.nextMealLabel,
    required this.nextMealTime,
    this.minutesUntilNext = 0,
    this.nextWindowRange = '',
    this.isTomorrow = false,
  });

  final bool isActive;
  final String mealName;
  final String windowLabel;
  final String displayText;
  final int remainingMinutes;
  final String remainingLabel;
  final double progress;
  final String endTimeLabel;
  final String nextMealLabel;
  final String nextMealTime;
  final int minutesUntilNext;
  final String nextWindowRange;
  /// True when the next meal occurs on the following calendar day (e.g., after Dinner).
  final bool isTomorrow;

  /// True strictly within 45 minutes before the next meal starts.
  bool get isUpcomingSoon =>
      !isActive && minutesUntilNext > 0 && minutesUntilNext <= 45;
}

class _MealSlotDef {
  const _MealSlotDef(this.name, this.startMin, this.endMin);
  final String name;
  final int startMin;
  final int endMin;
}

const _defaultMealWindows = <_MealSlotDef>[
  _MealSlotDef('Breakfast', 450, 570), // 7:30 AM – 9:30 AM
  _MealSlotDef('Lunch', 720, 870), // 12:00 PM – 2:30 PM
  _MealSlotDef('Snacks', 990, 1080), // 4:30 PM – 6:00 PM
  _MealSlotDef('Dinner', 1170, 1290), // 7:30 PM – 9:30 PM
];

String _formatRemaining(int mins) {
  final safe = mins < 0 ? 0 : mins;
  if (safe < 60) return '${safe}m left';
  final h = safe ~/ 60;
  final m = safe % 60;
  return m == 0 ? '${h}h left' : '${h}h ${m}m left';
}

String _formatSlotRange(
  int startMin,
  int endMin, {
  required bool use24Hour,
}) {
  final samePeriod = !use24Hour && (startMin ~/ 60 >= 12) == (endMin ~/ 60 >= 12);
  final start = formatClassTime(
    '$startMin',
    use24Hour: use24Hour,
    includePeriod: !samePeriod,
  );
  final end = formatClassTime('$endMin', use24Hour: use24Hour);
  return '$start – $end';
}

List<_MealSlotDef> _windowsForDate(DateTime date, WeeklyMessMenu? messMenu) {
  if (messMenu == null) return _defaultMealWindows;
  final weekdayIdx = (date.weekday - 1).clamp(0, 6);
  return [
    for (final def in _defaultMealWindows)
      () {
        final ov = messMenu.timingForDay(def.name.toLowerCase(), weekdayIdx);
        if (ov == null || !ov.isValid) return def;
        return _MealSlotDef(def.name, ov.startMinutes!, ov.endMinutes!);
      }(),
  ];
}

/// Returns the first Hostel Mess meal window overlapping `[startMin, endMin)`
/// (in minutes since midnight) on [date], respecting weekday/weekend overrides
/// from [messMenu] when available.
({String name, int startMin, int endMin})? findOverlappingMealWindow(
  DateTime date, {
  required int startMin,
  required int endMin,
  WeeklyMessMenu? messMenu,
}) {
  if (endMin <= startMin) return null;
  final windows = _windowsForDate(date, messMenu);
  for (final slot in windows) {
    if (slot.startMin < endMin && slot.endMin > startMin) {
      return (name: slot.name, startMin: slot.startMin, endMin: slot.endMin);
    }
  }
  return null;
}

/// Resolves the active or upcoming hostel mess meal window, respecting
/// weekday vs. weekend/Sunday timings from [messMenu] when available.
MealWindowStatus resolveActiveMealWindow(
  DateTime now, {
  required bool use24Hour,
  WeeklyMessMenu? messMenu,
}) {
  final mins = now.hour * 60 + now.minute;
  final windows = _windowsForDate(now, messMenu);

  for (var i = 0; i < windows.length; i++) {
    final slot = windows[i];
    if (mins >= slot.startMin && mins < slot.endMin) {
      final range = _formatSlotRange(
        slot.startMin,
        slot.endMin,
        use24Hour: use24Hour,
      );
      final duration = (slot.endMin - slot.startMin).clamp(1, 600);
      final rem = (slot.endMin - mins).clamp(0, duration);
      final prog = ((mins - slot.startMin) / duration).clamp(0.0, 1.0);
      final next = windows[(i + 1) % windows.length];
      final nextTime = formatClassTime('${next.startMin}', use24Hour: use24Hour);
      final nextRange = _formatSlotRange(
        next.startMin,
        next.endMin,
        use24Hour: use24Hour,
      );

      return MealWindowStatus(
        isActive: true,
        mealName: slot.name,
        windowLabel: range,
        displayText: '${slot.name} · $range',
        remainingMinutes: rem,
        remainingLabel: _formatRemaining(rem),
        progress: prog,
        endTimeLabel: formatClassTime('${slot.endMin}', use24Hour: use24Hour),
        nextMealLabel: next.name,
        nextMealTime: nextTime,
        minutesUntilNext: 0,
        nextWindowRange: nextRange,
      );
    }
  }

  final upcomingToday = windows.where((s) => s.startMin > mins).firstOrNull;
  final isTomorrow = upcomingToday == null;
  final nextWindows =
      isTomorrow ? _windowsForDate(now.add(const Duration(days: 1)), messMenu) : windows;
  final next = upcomingToday ?? nextWindows.first;
  final minsUntil =
      isTomorrow ? (1440 - mins) + next.startMin : (next.startMin - mins);
  final startStr = formatClassTime('${next.startMin}', use24Hour: use24Hour);
  final rangeStr = _formatSlotRange(
    next.startMin,
    next.endMin,
    use24Hour: use24Hour,
  );

  return MealWindowStatus(
    isActive: false,
    mealName: next.name,
    windowLabel: rangeStr,
    displayText: 'Next: ${next.name} · $startStr',
    remainingMinutes: 0,
    remainingLabel: '',
    progress: 0.0,
    endTimeLabel: startStr,
    nextMealLabel: next.name,
    nextMealTime: startStr,
    minutesUntilNext: minsUntil,
    nextWindowRange: rangeStr,
    isTomorrow: isTomorrow,
  );
}
