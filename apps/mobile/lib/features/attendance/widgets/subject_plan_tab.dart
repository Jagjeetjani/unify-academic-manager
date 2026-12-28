import 'package:flutter/material.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';

class SubjectPlanTab extends StatelessWidget {
  const SubjectPlanTab({
    super.key,
    required this.subject,
    required this.course,
    required this.goalPercent,
    required this.isCustomGoal,
    required this.isMuted,
    required this.onPickGoal,
    required this.onToggleMute,
  });

  final SubjectAttendance subject;
  final CourseInfo? course;
  final int goalPercent;
  final bool isCustomGoal;
  final bool isMuted;
  final VoidCallback onPickGoal;
  final ValueChanged<bool> onToggleMute;

  @override
  Widget build(BuildContext context) {
    final topics = course?.syllabusTopics ?? const <String>[];
    final hasPlan = topics.isNotEmpty;
    final plannedTotal = hasPlan
        ? (subject.delivered > topics.length * 8
            ? subject.delivered
            : topics.length * 8)
        : subject.delivered;
    final progress = plannedTotal <= 0
        ? 0.0
        : (subject.delivered / plannedTotal).clamp(0.0, 1.0);
    final completedUnits = hasPlan
        ? (progress * topics.length).floor().clamp(0, topics.length)
        : 0;
    final currentUnitIdx = hasPlan && completedUnits < topics.length
        ? completedUnits
        : (hasPlan ? topics.length - 1 : -1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Course Progress Card
        CuGroupedCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'COURSE PROGRESS',
                      style: CuType.kicker.copyWith(
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ),
                  if (hasPlan)
                    Text(
                      '${(progress * 100).round()}%',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: CuPalette.blue(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (!hasPlan)
                Text(
                  subject.delivered > 0
                      ? '${subject.delivered} lectures delivered · No syllabus plan synced yet'
                      : 'No syllabus plan synced yet',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: CuPalette.secondaryLabel(context),
                  ),
                )
              else ...[
                Text(
                  '${subject.delivered} of $plannedTotal lectures delivered',
                  style: CuType.rowTitle.copyWith(
                    color: CuPalette.label(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                CuSlimProgressBar(
                  progress: progress,
                  color: CuPalette.blue(context),
                  height: 6,
                ),
                if (currentUnitIdx >= 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Current unit: ${topics[currentUnitIdx]}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),

        // Syllabus Topics List
        if (hasPlan) ...[
          const CuSectionHeader(
            title: 'Syllabus Topics',
            padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
          ),
          CuInsetGroupedList(
            dividerIndent: 44,
            children: [
              for (var i = 0; i < topics.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      if (i < completedUnits)
                        Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: CuPalette.green(context),
                        )
                      else if (i == currentUnitIdx)
                        Icon(
                          Icons.radio_button_checked_rounded,
                          size: 18,
                          color: CuPalette.blue(context),
                        )
                      else
                        Icon(
                          Icons.radio_button_unchecked_rounded,
                          size: 18,
                          color: CuPalette.tertiaryLabel(context),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          topics[i],
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: i == currentUnitIdx
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: i <= currentUnitIdx
                                ? CuPalette.label(context)
                                : CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${i + 1}/${topics.length}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: CuPalette.tertiaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],

        // Subject Settings
        const CuSectionHeader(
          title: 'Subject Settings',
          padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
        ),
        CuInsetGroupedList(
          dividerIndent: 16,
          children: [
            ListTile(
              title: Text(
                'Attendance Goal',
                style: CuType.rowTitle.copyWith(fontSize: 15),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isCustomGoal
                        ? '$goalPercent% (Custom)'
                        : '$goalPercent% (Global)',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: CuPalette.tertiaryLabel(context),
                  ),
                ],
              ),
              onTap: onPickGoal,
            ),
            SwitchListTile(
              title: Text(
                'Mute from Overall %',
                style: CuType.rowTitle.copyWith(fontSize: 15),
              ),
              value: isMuted,
              onChanged: onToggleMute,
            ),
          ],
        ),
      ],
    );
  }
}
