import '../timetable/timetable_helpers.dart';

class MealWindowStatus {
  const MealWindowStatus({
    required this.isActive,
    required this.mealName,
    required this.windowLabel,
    required this.displayText,
  });

  final bool isActive;
  final String mealName;
  final String windowLabel;
  final String displayText;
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

/// Resolves the active or next hostel mess meal window using 12-hour (default)
/// or 24-hour formatting consistently with `Timetable`.
MealWindowStatus resolveActiveMealWindow(
  DateTime now, {
  required bool use24Hour,
}) {
  final mins = now.hour * 60 + now.minute;

  for (final slot in _mealWindows) {
    if (mins >= slot.startMin && mins < slot.endMin) {
      final start = formatClassTime(
        '${slot.startMin}',
        use24Hour: use24Hour,
        includePeriod: use24Hour || (slot.startMin ~/ 60 >= 12) != (slot.endMin ~/ 60 >= 12),
      );
      final end = formatClassTime('${slot.endMin}', use24Hour: use24Hour);
      final range = '$start – $end';
      return MealWindowStatus(
        isActive: true,
        mealName: slot.name,
        windowLabel: range,
        displayText: '${slot.name} · $range',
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
  );
}
