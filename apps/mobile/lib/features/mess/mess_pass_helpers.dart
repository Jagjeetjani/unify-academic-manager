import '../timetable/timetable_helpers.dart';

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
}

class _MealSlotDef {
  const _MealSlotDef(this.name, this.startMin, this.endMin);
  final String name;
  final int startMin;
  final int endMin;
}

const _mealWindows = <_MealSlotDef>[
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

/// Resolves the active or next hostel mess meal window using 12-hour (default)
/// or 24-hour formatting consistently with `Timetable`.
MealWindowStatus resolveActiveMealWindow(
  DateTime now, {
  required bool use24Hour,
}) {
  final mins = now.hour * 60 + now.minute;

  for (var i = 0; i < _mealWindows.length; i++) {
    final slot = _mealWindows[i];
    if (mins >= slot.startMin && mins < slot.endMin) {
      final start = formatClassTime(
        '${slot.startMin}',
        use24Hour: use24Hour,
        includePeriod:
            use24Hour || (slot.startMin ~/ 60 >= 12) != (slot.endMin ~/ 60 >= 12),
      );
      final end = formatClassTime('${slot.endMin}', use24Hour: use24Hour);
      final range = '$start – $end';
      final duration = (slot.endMin - slot.startMin).clamp(1, 600);
      final rem = (slot.endMin - mins).clamp(0, duration);
      final prog = ((mins - slot.startMin) / duration).clamp(0.0, 1.0);
      final next = _mealWindows[(i + 1) % _mealWindows.length];
      final nextTime = formatClassTime('${next.startMin}', use24Hour: use24Hour);

      return MealWindowStatus(
        isActive: true,
        mealName: slot.name,
        windowLabel: range,
        displayText: '${slot.name} · $range',
        remainingMinutes: rem,
        remainingLabel: _formatRemaining(rem),
        progress: prog,
        endTimeLabel: end,
        nextMealLabel: next.name,
        nextMealTime: nextTime,
      );
    }
  }

  final next = _mealWindows.where((s) => s.startMin > mins).firstOrNull ??
      _mealWindows.first;
  final startStr = formatClassTime('${next.startMin}', use24Hour: use24Hour);
  return MealWindowStatus(
    isActive: false,
    mealName: next.name,
    windowLabel: startStr,
    displayText: 'Next: ${next.name} · $startStr',
    remainingMinutes: 0,
    remainingLabel: '',
    progress: 0.0,
    endTimeLabel: startStr,
    nextMealLabel: next.name,
    nextMealTime: startStr,
  );
}
