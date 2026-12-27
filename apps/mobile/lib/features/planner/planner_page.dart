import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class PlannerPage extends ConsumerStatefulWidget {
  const PlannerPage({super.key});

  @override
  ConsumerState<PlannerPage> createState() => _PlannerPageState();
}

class _PlannerPageState extends ConsumerState<PlannerPage> {
  String _filter = 'All';

  Future<void> _showAddDialog() async {
    final titleCtrl = TextEditingController();
    final detailsCtrl = TextEditingController();
    String kind = 'Homework';
    final subjects = ref.read(appControllerProvider).snapshot?.attendance ?? const [];
    String subjectCode = subjects.isNotEmpty ? subjects.first.subjectCode : '';
    DateTime? dueDate = DateTime.now().add(const Duration(days: 2));

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('New Task / Note', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              TextField(
                controller: titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: detailsCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Notes / Details (optional)'),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: ['Homework', 'Assignment', 'ExamPrep', 'Note']
                    .map((k) => ChoiceChip(
                          label: Text(k),
                          selected: kind == k,
                          onSelected: (_) => setModalState(() => kind = k),
                        ))
                    .toList(),
              ),
              if (subjects.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: subjectCode,
                  decoration: const InputDecoration(labelText: 'Link to Subject'),
                  items: subjects
                      .map((s) => DropdownMenuItem(
                            value: s.subjectCode,
                            child: Text('${s.subjectCode} — ${s.subjectName}', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) => setModalState(() => subjectCode = v ?? ''),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: dueDate ?? DateTime.now(),
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) setModalState(() => dueDate = picked);
                    },
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text(
                      dueDate == null
                          ? 'No due date'
                          : '${dueDate!.year}-${dueDate!.month.toString().padLeft(2, "0")}-${dueDate!.day.toString().padLeft(2, "0")}',
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      final isoDue = dueDate == null
                          ? null
                          : '${dueDate!.year}-${dueDate!.month.toString().padLeft(2, "0")}-${dueDate!.day.toString().padLeft(2, "0")}';
                      await ref.read(appControllerProvider.notifier).upsertTask(
                            PlannerTask(
                              id: 't_${DateTime.now().microsecondsSinceEpoch}',
                              title: titleCtrl.text.trim(),
                              kind: kind,
                              details: detailsCtrl.text.trim(),
                              subjectCode: subjectCode,
                              dueDateIso: isoDue,
                              createdAtIso: DateTime.now().toIso8601String(),
                            ),
                          );
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    titleCtrl.dispose();
    detailsCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(appControllerProvider).tasks;
    final filtered = _filter == 'All'
        ? all
        : all.where((t) => t.kind == _filter).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Homework & Notes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 50,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              scrollDirection: Axis.horizontal,
              children: ['All', 'Homework', 'Assignment', 'ExamPrep', 'Note']
                  .map((k) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(k),
                          selected: _filter == k,
                          onSelected: (_) => setState(() => _filter = k),
                        ),
                      ))
                  .toList(),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? EmptyHint(
                    icon: Icons.task_alt_rounded,
                    title: 'Nothing here yet',
                    subtitle: 'Track CUIMS homework, lab files, exam prep, and notes offline with scheduled due-date reminders.',
                    action: FilledButton.icon(
                      onPressed: _showAddDialog,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add first task'),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final t = filtered[i];
                      return SurfaceCard(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: CheckboxListTile(
                          value: t.isCompleted,
                          onChanged: (v) => ref.read(appControllerProvider.notifier).upsertTask(
                                t.copyWith(isCompleted: v ?? false),
                              ),
                          title: Text(
                            t.title,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              decoration: t.isCompleted ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          subtitle: Text(
                            [
                              t.kind,
                              if (t.subjectCode.isNotEmpty) t.subjectCode,
                              if (t.dueDateIso != null) 'Due ${t.dueDateIso}',
                            ].join(' • '),
                          ),
                          secondary: IconButton(
                            onPressed: () => ref.read(appControllerProvider.notifier).deleteTask(t.id),
                            icon: const Icon(Icons.delete_outline, color: CuPalette.danger, size: 20),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
