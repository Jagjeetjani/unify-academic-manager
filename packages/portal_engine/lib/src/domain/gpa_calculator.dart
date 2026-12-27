import '../models/academic_models.dart';

/// CU 10-point grading scale & What-If SGPA/CGPA studio engine.
class GpaCalculator {
  const GpaCalculator._();

  static const Map<String, double> defaultCuScale = {
    'O': 10.0,
    'A+': 9.0,
    'A': 8.0,
    'B+': 7.0,
    'B': 6.0,
    'C': 5.0,
    'P': 4.0,
    'D': 4.0,
    'F': 0.0,
    'I': 0.0,
    'AB': 0.0,
  };

  static List<String> get orderedGrades =>
      const ['O', 'A+', 'A', 'B+', 'B', 'C', 'P', 'F'];

  static double pointsForGrade(
    String grade, {
    Map<String, double>? customScale,
  }) {
    final scale = customScale ?? defaultCuScale;
    return scale[grade.trim().toUpperCase()] ?? 0.0;
  }

  static double calculateSgpa(
    List<SubjectGrade> subjects, {
    Map<String, double>? customScale,
  }) {
    var weightedSum = 0.0;
    var credits = 0.0;
    for (final s in subjects) {
      if (s.credits <= 0) continue;
      final pts = s.gradePoints ?? pointsForGrade(s.grade, customScale: customScale);
      weightedSum += pts * s.credits;
      credits += s.credits;
    }
    return credits <= 0 ? 0.0 : weightedSum / credits;
  }

  /// Calculates cumulative CGPA across completed semesters plus an optional What-If semester.
  static double calculateProjectedCgpa({
    required List<SemesterResult> completedSemesters,
    required List<SubjectGrade> simulatedSubjects,
    Map<String, double>? customScale,
  }) {
    var totalWeighted = 0.0;
    var totalCredits = 0.0;
    for (final sem in completedSemesters) {
      final semCredits = sem.totalCredits > 0 ? sem.totalCredits : 20.0;
      totalWeighted += sem.sgpa * semCredits;
      totalCredits += semCredits;
    }
    for (final s in simulatedSubjects) {
      if (s.credits <= 0) continue;
      final pts = s.gradePoints ?? pointsForGrade(s.grade, customScale: customScale);
      totalWeighted += pts * s.credits;
      totalCredits += s.credits;
    }
    return totalCredits <= 0 ? 0.0 : totalWeighted / totalCredits;
  }
}
