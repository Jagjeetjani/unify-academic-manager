import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'campus_shared.dart';

class CoursesPage extends ConsumerWidget {
  const CoursesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses =
        ref.watch(appControllerProvider).snapshot?.courses ?? const [];
    final totalCredits = courses.fold(0.0, (s, c) => s + c.credits);
    return Scaffold(
      appBar: AppBar(title: const Text('Courses & Plans')),
      body: LazySection(
        section: 'courses',
        child: courses.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  EmptyHint(
                    icon: Icons.menu_book_rounded,
                    title: 'No courses loaded',
                    subtitle:
                        'Pull to refresh to view enrolled courses and syllabus.',
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Text(
                          '${courses.length} Enrolled Courses',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const Spacer(),
                        StatusPill(
                          label: totalCredits > 0
                              ? '${totalCredits.toStringAsFixed(1)} Credits'
                              : '${courses.where((c) => c.coursePlanUrl.isNotEmpty).length} Plans',
                          color: CuPalette.lab,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...courses.map((c) {
                    final meta = [
                      c.courseCode,
                      if (c.credits > 0) '${c.credits} cr',
                      if (c.section.isNotEmpty) c.section,
                      if (c.category.isNotEmpty) c.category,
                      if (c.faculty.isNotEmpty) c.faculty,
                    ].join(' • ');
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SurfaceCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text(
                            c.courseName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(meta),
                          trailing: c.coursePlanUrl.isNotEmpty
                              ? const StatusPill(
                                  label: 'Plan',
                                  color: CuPalette.safe,
                                )
                              : null,
                          children: c.syllabusTopics.isEmpty
                              ? [
                                  Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Text(
                                      c.coursePlanUrl.isNotEmpty
                                          ? 'Lecture plan available on CUIMS.'
                                          : 'No syllabus topics listed.',
                                    ),
                                  ),
                                ]
                              : c.syllabusTopics
                                  .map((t) => ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: const Icon(
                                          Icons.check_circle_outline,
                                          size: 16,
                                          color: CuPalette.safe,
                                        ),
                                        title: Text(t),
                                      ))
                                  .toList(),
                        ),
                      ),
                    );
                  }),
                ],
              ),
      ),
    );
  }
}
