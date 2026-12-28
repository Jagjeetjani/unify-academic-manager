import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import 'timetable_helpers.dart';

/// Opens the Apple-style modal bottom sheet for a timetable slot with
/// `slotCount`-aware bunk impact simulation and persisted quick class notes.
Future<void> showClassDetailSheet(
  BuildContext context, {
  required MergedTimetableSlot slot,
  required SubjectAttendance? attendance,
  required double targetPercent,
  required bool use24Hour,
  required String initialNote,
  required ValueChanged<String> onSaveNote,
}) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => ClassDetailSheet(
      slot: slot,
      attendance: attendance,
      targetPercent: targetPercent,
      use24Hour: use24Hour,
      initialNote: initialNote,
      onSaveNote: onSaveNote,
    ),
  );
}

class ClassDetailSheet extends StatefulWidget {
  const ClassDetailSheet({
    super.key,
    required this.slot,
    required this.attendance,
    required this.targetPercent,
    required this.use24Hour,
    required this.initialNote,
    required this.onSaveNote,
  });

  final MergedTimetableSlot slot;
  final SubjectAttendance? attendance;
  final double targetPercent;
  final bool use24Hour;
  final String initialNote;
  final ValueChanged<String> onSaveNote;

  @override
  State<ClassDetailSheet> createState() => _ClassDetailSheetState();
}

class _ClassDetailSheetState extends State<ClassDetailSheet> {
  static const _suggestions = [
    'Bring lab file',
    'Quiz',
    'Submit assignment',
  ];

  late final TextEditingController _noteCtrl =
      TextEditingController(text: widget.initialNote);

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  void _save(String raw) {
    HapticFeedback.selectionClick();
    widget.onSaveNote(raw.trim());
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final sheetBg = isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas;
    final slot = widget.slot;
    final att = widget.attendance;
    final room = formatRoomLabel(slot.room);
    final group = formatGroupLabel(slot.group);
    final timeRange = formatTimeRange(
      slot.startTime,
      slot.endTime,
      use24Hour: widget.use24Hour,
    );
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: isDark
            ? Border(
                top: BorderSide(
                  color: CuPalette.cardBorder(context),
                  width: 0.6,
                ),
              )
            : null,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          10,
          16,
          (bottomInset > 0 ? bottomInset : safeBottom) + 18,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: CuPalette.tertiaryLabel(context).withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Header: Type chip + code + time + full untruncated subject name
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SubjectTypeChip(type: slot.sessionType),
                if (slot.subjectCode.trim().isNotEmpty)
                  Text(
                    slot.subjectCode.trim(),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (slot.isMerged)
                  StatusPill(
                    label: '${slot.slotCount} slots',
                    color: CuPalette.blue(context),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              slot.subjectName,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.35,
                height: 1.2,
                color: CuPalette.label(context),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _SheetMetaItem(icon: Icons.schedule_rounded, label: timeRange),
                _SheetMetaItem(icon: Icons.room_outlined, label: room),
                if (slot.teacherName.trim().isNotEmpty)
                  _SheetMetaItem(
                    icon: Icons.person_outline_rounded,
                    label: slot.teacherName.trim(),
                  ),
                if (group.isNotEmpty)
                  _SheetMetaItem(icon: Icons.group_outlined, label: group),
              ],
            ),
            const SizedBox(height: 14),

            // Bunk Impact Card
            _BunkImpactCard(
              attendance: att,
              slotCount: slot.slotCount,
              targetPercent: widget.targetPercent,
            ),
            const SizedBox(height: 12),

            // Quick Class Note Card
            CuGroupedCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'QUICK NOTE',
                    style: CuType.kicker.copyWith(
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteCtrl,
                    textInputAction: TextInputAction.done,
                    onSubmitted: _save,
                    decoration: const InputDecoration(
                      hintText: 'Add reminder for this class...',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final suggestion in _suggestions)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            suggestion,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() => _noteCtrl.text = suggestion);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (widget.initialNote.isNotEmpty)
                        TextButton(
                          onPressed: () => _save(''),
                          style: TextButton.styleFrom(
                            foregroundColor: CuPalette.red(context),
                          ),
                          child: const Text('Clear'),
                        ),
                      const Spacer(),
                      FilledButton.tonal(
                        onPressed: () => _save(_noteCtrl.text),
                        child: const Text('Save Note'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            if (att != null) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () {
                  final code = Uri.encodeComponent(att.subjectCode);
                  Navigator.of(context).pop();
                  context.push('/attendance/$code');
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text(
                  'Open Subject Detail',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SheetMetaItem extends StatelessWidget {
  const _SheetMetaItem({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: CuPalette.secondaryLabel(context)),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: CuPalette.secondaryLabel(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
}

class _BunkImpactCard extends StatelessWidget {
  const _BunkImpactCard({
    required this.attendance,
    required this.slotCount,
    required this.targetPercent,
  });

  final SubjectAttendance? attendance;
  final int slotCount;
  final double targetPercent;

  @override
  Widget build(BuildContext context) {
    final att = attendance;
    if (att == null || att.delivered <= 0) {
      return CuGroupedCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'BUNK IMPACT',
              style: CuType.kicker.copyWith(
                color: CuPalette.secondaryLabel(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'No attendance records yet',
              style: TextStyle(
                fontSize: 13.5,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
          ],
        ),
      );
    }

    final impact = computeBunkImpact(
      subject: att,
      slotCount: slotCount,
      targetPercent: targetPercent,
    );
    final green = CuPalette.green(context);
    final red = CuPalette.red(context);
    final isDark = CuPalette.isDark(context);

    final skipColor = impact.isSafeToSkip ? green : red;
    final skipStatus = impact.isSafeToSkip
        ? (impact.safeSkipRemainingAfterSkip > 0
            ? 'Safe — can still skip ${impact.safeSkipRemainingAfterSkip} more'
            : 'Safe — right at goal after skip')
        : 'Short — need ${impact.mustAttendAfterSkip} more to recover';

    return CuGroupedCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'BUNK IMPACT',
                style: CuType.kicker.copyWith(
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
              const Spacer(),
              if (slotCount > 1)
                StatusPill(
                  label: 'Counts as $slotCount classes',
                  color: CuPalette.orange(context),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${att.effectiveAttended} / ${att.delivered} (${impact.currentPercentage.toStringAsFixed(1)}%) · Goal ${targetPercent.toInt()}%',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: CuPalette.label(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: skipColor.withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Skip this class',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: skipColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      CuAnimatedNumber(
                        value: impact.afterSkipPercentage,
                        builder: (_, v) => Text(
                          '${v.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Text(
                        '${impact.afterSkipDelta >= 0 ? '+' : ''}${impact.afterSkipDelta.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: skipColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        skipStatus,
                        style: TextStyle(
                          fontSize: 11,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: green.withValues(alpha: isDark ? 0.14 : 0.09),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Attend this class',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: green,
                        ),
                      ),
                      const SizedBox(height: 3),
                      CuAnimatedNumber(
                        value: impact.afterAttendPercentage,
                        builder: (_, v) => Text(
                          '${v.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: CuPalette.label(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Text(
                        '+${impact.afterAttendDelta.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: green,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Adds +$slotCount attended',
                        style: TextStyle(
                          fontSize: 11,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
