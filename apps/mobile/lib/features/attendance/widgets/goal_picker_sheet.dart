import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
