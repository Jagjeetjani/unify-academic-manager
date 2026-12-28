import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';

/// Shared Apple-style modal sheet for picking a per-subject attendance goal
/// override (or resetting to the global default target).
Future<void> showSubjectGoalPickerSheet(
  BuildContext context, {
  required String subjectName,
  required int globalGoal,
  required int? currentOverride,
  required ValueChanged<int?> onSelected,
}) {
  HapticFeedback.selectionClick();
  const options = [65, 70, 75, 80, 85, 90];
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: CuPalette.isDark(context)
        ? CuPalette.darkCanvas
        : CuPalette.lightCanvas,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Attendance Goal',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: CuPalette.label(ctx),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subjectName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: CuPalette.secondaryLabel(ctx),
              ),
            ),
            const SizedBox(height: 12),
            CuInsetGroupedList(
              dividerIndent: 16,
              children: [
                ListTile(
                  title: Text(
                    'Global ($globalGoal%)',
                    style: CuType.rowTitle.copyWith(fontSize: 15),
                  ),
                  subtitle: const Text('Use default goal from Settings'),
                  trailing: currentOverride == null
                      ? Icon(Icons.check_rounded, color: CuPalette.blue(ctx))
                      : null,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.pop(ctx);
                    onSelected(null);
                  },
                ),
                for (final g in options)
                  ListTile(
                    title: Text(
                      '$g%',
                      style: CuType.rowTitle.copyWith(
                        fontSize: 15,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    trailing: currentOverride == g
                        ? Icon(Icons.check_rounded, color: CuPalette.blue(ctx))
                        : null,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.pop(ctx);
                      onSelected(g);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Apple-style modal bottom sheet with a `65%–90%` slider, live recovery preview,
/// and `Reset to Global` action for per-subject attendance goals.
Future<void> showSubjectGoalSliderSheet(
  BuildContext context, {
  required SubjectAttendance subject,
  required int globalGoal,
  required int? currentOverride,
  required ValueChanged<int?> onChanged,
}) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    backgroundColor: CuPalette.isDark(context)
        ? CuPalette.darkCanvas
        : CuPalette.lightCanvas,
    builder: (ctx) => _GoalSliderSheetBody(
      subject: subject,
      globalGoal: globalGoal,
      currentOverride: currentOverride,
      onChanged: onChanged,
    ),
  );
}

class _GoalSliderSheetBody extends StatefulWidget {
  const _GoalSliderSheetBody({
    required this.subject,
    required this.globalGoal,
    required this.currentOverride,
    required this.onChanged,
  });

  final SubjectAttendance subject;
  final int globalGoal;
  final int? currentOverride;
  final ValueChanged<int?> onChanged;

  @override
  State<_GoalSliderSheetBody> createState() => _GoalSliderSheetBodyState();
}

class _GoalSliderSheetBodyState extends State<_GoalSliderSheetBody> {
  late int _goal =
      (widget.currentOverride ?? widget.globalGoal).clamp(65, 90);

  @override
  Widget build(BuildContext context) {
    final s = widget.subject;
    final hasClasses = s.delivered > 0;
    final g = _goal.toDouble();
    final need = AttendancePredictor.mustAttend(
      effectiveAttended: s.effectiveAttended,
      delivered: s.delivered,
      targetPercent: g,
    );
    final skip = AttendancePredictor.safeToSkip(
      effectiveAttended: s.effectiveAttended,
      delivered: s.delivered,
      targetPercent: g,
    );
    final preview = !hasClasses
        ? 'No classes delivered yet.'
        : (s.percentage < g
            ? 'Attend $need consecutive class${need == 1 ? '' : 'es'} to reach $_goal%.'
            : (skip > 0
                ? 'Safe — can skip $skip class${skip == 1 ? '' : 'es'}.'
                : 'Right at $_goal% goal.'));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Attendance Goal',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: CuPalette.label(context),
                    ),
                  ),
                ),
                Text(
                  '$_goal%',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.blue(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              s.subjectName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
            const SizedBox(height: 12),
            Slider(
              value: _goal.toDouble(),
              min: 65,
              max: 90,
              divisions: 25,
              activeColor: CuPalette.blue(context),
              onChanged: (v) {
                final next = v.round();
                setState(() => _goal = next);
                widget.onChanged(next);
              },
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('65%', style: TextStyle(fontSize: 11)),
                  Text('75%', style: TextStyle(fontSize: 11)),
                  Text('80%', style: TextStyle(fontSize: 11)),
                  Text('85%', style: TextStyle(fontSize: 11)),
                  Text('90%', style: TextStyle(fontSize: 11)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              preview,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (widget.currentOverride != null)
                  TextButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      widget.onChanged(null);
                      Navigator.pop(context);
                    },
                    child: Text('Reset to Global (${widget.globalGoal}%)'),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
