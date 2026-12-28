import 'package:cu_pulse/core/widgets/shared_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

void main() {
  group('effectiveGoalForSubject & computeOverallAttendance', () {
    test('falls back to global target and respects clamped per-subject override', () {
      const prefs = AppPreferences(
        targetAttendance: 75.0,
        subjectGoals: {'23CST-101': 80, '23CST-102': 99, '23CST-103': 45},
      );
      expect(hasCustomSubjectGoal(prefs, '23cst-101'), isTrue);
      expect(hasCustomSubjectGoal(prefs, '23CST-999'), isFalse);
      expect(effectiveGoalForSubject(prefs, '23cst-101'), 80);
      expect(effectiveGoalForSubject(prefs, '23CST-102'), 95);
      expect(effectiveGoalForSubject(prefs, '23CST-103'), 60);
      expect(effectiveGoalForSubject(prefs, '23CST-999'), 75);
    });

    test('computeOverallAttendance evaluates short subjects against per-subject goals', () {
      const subjects = [
        // 78% — safe at global 75%, short at custom 80%
        SubjectAttendance(
          subjectCode: '23CST-101',
          subjectName: 'Course A',
          delivered: 50,
          attended: 39,
        ),
        // 0/0 — never counted as short
        SubjectAttendance(
          subjectCode: '23CST-102',
          subjectName: 'Course B',
          delivered: 0,
          attended: 0,
        ),
      ];
      final globalOnly = computeOverallAttendance(
        subjects: subjects,
        hiddenCodes: const {},
        targetPercent: 75.0,
      );
      expect(globalOnly.shortSubjects, isEmpty);

      final withOverride = computeOverallAttendance(
        subjects: subjects,
        hiddenCodes: const {},
        targetPercent: 75.0,
        subjectGoals: const {'23CST-101': 80},
      );
      expect(withOverride.shortSubjects.length, 1);
      expect(withOverride.shortSubjects.first.subjectCode, '23CST-101');
    });
  });

  group('CuGoalTickProgressBar.computeTickLeft', () {
    test('positions vertical notch accurately at 75% and 80%', () {
      expect(
        CuGoalTickProgressBar.computeTickLeft(
          maxWidth: 200,
          goalPercent: 75,
          tickWidth: 2.0,
        ),
        closeTo(149.0, 0.01),
      );
      expect(
        CuGoalTickProgressBar.computeTickLeft(
          maxWidth: 200,
          goalPercent: 80,
          tickWidth: 2.0,
        ),
        closeTo(159.0, 0.01),
      );
    });
  });
}
