import 'package:cu_pulse/features/mess/mess_pass_helpers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveActiveMealWindow', () {
    test('identifies active meal windows in 12h default mode', () {
      final breakfast = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 8, 15),
        use24Hour: false,
      );
      expect(breakfast.isActive, isTrue);
      expect(breakfast.mealName, 'Breakfast');
      expect(breakfast.displayText, 'Breakfast · 7:30 – 9:30 AM');
      expect(breakfast.remainingLabel, '1h 15m left');
      expect(breakfast.progress, closeTo(45 / 120, 0.01));

      final lunch = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 12, 30),
        use24Hour: false,
      );
      expect(lunch.isActive, isTrue);
      expect(lunch.mealName, 'Lunch');
      expect(lunch.displayText, 'Lunch · 12:00 – 2:30 PM');
      expect(lunch.remainingLabel, '2h left');
      expect(lunch.progress, closeTo(0.20, 0.01));

      final snacks = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 17, 0),
        use24Hour: false,
      );
      expect(snacks.isActive, isTrue);
      expect(snacks.mealName, 'Snacks');
      expect(snacks.displayText, 'Snacks · 4:30 – 6:00 PM');
      expect(snacks.remainingLabel, '1h left');

      final dinner = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 20, 0),
        use24Hour: false,
      );
      expect(dinner.isActive, isTrue);
      expect(dinner.mealName, 'Dinner');
      expect(dinner.displayText, 'Dinner · 7:30 – 9:30 PM');
      expect(dinner.remainingLabel, '1h 30m left');
    });

    test('identifies active and off-hour transitions in 24h mode', () {
      final lunch24 = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 13, 0),
        use24Hour: true,
      );
      expect(lunch24.isActive, isTrue);
      expect(lunch24.displayText, 'Lunch · 12:00 – 14:30');

      final early = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 6, 30),
        use24Hour: false,
      );
      expect(early.isActive, isFalse);
      expect(early.mealName, 'Breakfast');
      expect(early.nextMealLabel, 'Breakfast');
      expect(early.nextMealTime, '7:30 AM');
      expect(early.displayText, 'Next: Breakfast · 7:30 AM');

      final between = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 15, 15),
        use24Hour: true,
      );
      expect(between.isActive, isFalse);
      expect(between.mealName, 'Snacks');
      expect(between.nextMealLabel, 'Snacks');
      expect(between.nextMealTime, '16:30');
      expect(between.displayText, 'Next: Snacks · 16:30');

      final late = resolveActiveMealWindow(
        DateTime(2026, 12, 28, 22, 0),
        use24Hour: false,
      );
      expect(late.isActive, isFalse);
      expect(late.mealName, 'Breakfast');
      expect(late.displayText, 'Next: Breakfast · 7:30 AM');
    });
  });
}
