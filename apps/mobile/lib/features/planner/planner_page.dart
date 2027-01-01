import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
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

  Future<void> _openTaskSheet({PlannerTask? existing}) async {
    final subjects = ref.read(appControllerProvider).snapshot?.attendance ?? const [];
    final saved = await showModalBottomSheet<PlannerTask>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _TaskEditorSheet(existing: existing, subjects: subjects),
    );
    if (saved != null) {
      await ref.read(appControllerProvider.notifier).upsertTask(saved);
    }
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
        onPressed: () => _openTaskSheet(),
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
                      onPressed: () => _openTaskSheet(),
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
                      final meta = [
                        t.kind,
                        if (t.subjectCode.isNotEmpty) t.subjectCode,
                        if (t.dueDateIso != null) 'Due ${t.dueDateIso}',
                      ].join(' • ');
                      return SurfaceCard(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        onTap: () => _openTaskSheet(existing: t),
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
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(meta),
                              if (t.details.trim().isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  t.details.trim(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          secondary: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edit',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _openTaskSheet(existing: t),
                                icon: const Icon(Icons.edit_outlined, size: 19),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => ref.read(appControllerProvider.notifier).deleteTask(t.id),
                                icon: const Icon(Icons.delete_outline, color: CuPalette.danger, size: 20),
                              ),
                            ],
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

class _TaskEditorSheet extends StatefulWidget {
  const _TaskEditorSheet({this.existing, required this.subjects});
  final PlannerTask? existing;
  final List<SubjectAttendance> subjects;

  @override
  State<_TaskEditorSheet> createState() => _TaskEditorSheetState();
}

class _TaskEditorSheetState extends State<_TaskEditorSheet> {
  late final TextEditingController _titleCtrl =
      TextEditingController(text: widget.existing?.title ?? '');
  late final TextEditingController _detailsCtrl =
      TextEditingController(text: widget.existing?.details ?? '');
  late String _kind = widget.existing?.kind ?? 'Homework';
  late String _subjectCode = () {
    final existingCode = widget.existing?.subjectCode ?? '';
    if (existingCode.isNotEmpty &&
        widget.subjects.any((s) => s.subjectCode == existingCode)) {
      return existingCode;
    }
    return widget.subjects.isNotEmpty ? widget.subjects.first.subjectCode : '';
  }();
  late DateTime? _dueDate = widget.existing == null
      ? DateTime.now().add(const Duration(days: 2))
      : (widget.existing!.dueDateIso == null
          ? null
          : DateTime.tryParse(widget.existing!.dueDateIso!));
  String? _titleError;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _detailsCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _titleError = 'Title is required.');
      return;
    }
    final isoDue = _dueDate == null
        ? null
        : '${_dueDate!.year}-${_dueDate!.month.toString().padLeft(2, "0")}-${_dueDate!.day.toString().padLeft(2, "0")}';
    final task = PlannerTask(
      id: widget.existing?.id ?? 't_${DateTime.now().microsecondsSinceEpoch}',
      title: title,
      kind: _kind,
      details: _detailsCtrl.text.trim(),
      subjectCode: _subjectCode,
      dueDateIso: isoDue,
      isCompleted: widget.existing?.isCompleted ?? false,
      createdAtIso:
          widget.existing?.createdAtIso ?? DateTime.now().toIso8601String(),
    );
    Navigator.pop(context, task);
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final minDate = DateTime(today.year - 1, today.month, today.day);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.existing == null ? 'New Task / Note' : 'Edit Task / Note',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _titleCtrl,
            autofocus: widget.existing == null,
            decoration: InputDecoration(
              labelText: 'Title',
              errorText: _titleError,
            ),
            onChanged: (_) {
              if (_titleError != null) setState(() => _titleError = null);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _detailsCtrl,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes / Details (optional)'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: ['Homework', 'Assignment', 'ExamPrep', 'Note']
                .map((k) => ChoiceChip(
                      label: Text(k),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ))
                .toList(),
          ),
          if (widget.subjects.isNotEmpty) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _subjectCode,
              decoration: const InputDecoration(labelText: 'Link to Subject'),
              items: widget.subjects
                  .map((s) => DropdownMenuItem(
                        value: s.subjectCode,
                        child: Text(
                          '${s.subjectCode} — ${s.subjectName}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _subjectCode = v ?? ''),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _dueDate ?? today,
                    firstDate: minDate,
                    lastDate: today.add(const Duration(days: 365)),
                  );
                  if (!mounted) return;
                  if (picked != null) setState(() => _dueDate = picked);
                },
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  _dueDate == null
                      ? 'No due date'
                      : '${_dueDate!.year}-${_dueDate!.month.toString().padLeft(2, "0")}-${_dueDate!.day.toString().padLeft(2, "0")}',
                ),
              ),
              if (_dueDate != null)
                IconButton(
                  tooltip: 'Clear due date',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _dueDate = null),
                  icon: const Icon(Icons.close_rounded, size: 16),
                ),
              const Spacer(),
              FilledButton(onPressed: _save, child: const Text('Save')),
            ],
          ),
        ],
      ),
    );
  }
}
