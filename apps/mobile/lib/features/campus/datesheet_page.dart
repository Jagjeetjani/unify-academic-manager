import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../dashboard/home_context_resolver.dart';
import 'campus_shared.dart';
import 'datesheet_helpers.dart';

export 'datesheet_helpers.dart';

String _countdownLabel(int daysLeft) {
  if (daysLeft <= 0) return 'Today';
  if (daysLeft == 1) return 'Tomorrow';
  return 'In $daysLeft days';
}

class _ParsedExam {
  const _ParsedExam({
    required this.entry,
    required this.start,
    required this.dayDiff,
  });

  final ExamScheduleEntry entry;
  final DateTime? start;
  final int? dayDiff;
}

class DateSheetPage extends ConsumerWidget {
  const DateSheetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final exams = state.snapshot?.dateSheet ?? const <ExamScheduleEntry>[];
    final messages = state.resolvedImportantMessages;
    final roomMatches = matchExamRooms(exams, messages);
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);

    final upcoming = <_ParsedExam>[];
    final tba = <_ParsedExam>[];
    final completed = <_ParsedExam>[];
    for (final e in exams) {
      final start = HomeContextResolver.parseExamStart(e);
      if (start == null) {
        tba.add(_ParsedExam(entry: e, start: null, dayDiff: null));
        continue;
      }
      final dayDiff = DateTime(start.year, start.month, start.day)
          .difference(todayDate)
          .inDays;
      final item = _ParsedExam(entry: e, start: start, dayDiff: dayDiff);
      if (dayDiff < 0) {
        completed.add(item);
      } else {
        upcoming.add(item);
      }
    }

    upcoming.sort((a, b) => a.start!.compareTo(b.start!));
    completed.sort((a, b) => b.start!.compareTo(a.start!));

    final bottomPad = 24 + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Exam Date Sheet'),
        actions: [
          CuAnimatedRefreshButton(
            tooltip: 'Refresh date sheet',
            size: 20,
            isLoading: state.isSectionBusy('dateSheet'),
            completedSeq: state.completedSeqFor('dateSheet'),
            onPressed: () => ref
                .read(appControllerProvider.notifier)
                .forceRefreshSection('dateSheet'),
          ),
          if (exams.isNotEmpty)
            IconButton(
              tooltip: 'Export exams .ics',
              onPressed: () => Share.share(
                IcsExporter.exportDateSheet(exams),
                subject: 'Unify Exam Date Sheet (.ics)',
              ),
              icon: const Icon(Icons.ios_share_rounded),
            ),
        ],
      ),
      body: LazySection(
        section: 'dateSheet',
        child: exams.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
                children: [
                  if (messages.isNotEmpty) ...[
                    _ImportantMessagesCard(messages: messages),
                    const SizedBox(height: 16),
                  ],
                  const SizedBox(height: 90),
                  const EmptyHint(
                    icon: Icons.event_note_outlined,
                    title: 'No exam schedule yet',
                    subtitle: 'Pull to refresh to check CUIMS date sheet.',
                  ),
                ],
              )
            : ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
                children: [
                  if (messages.isNotEmpty) ...[
                    _ImportantMessagesCard(messages: messages),
                    const SizedBox(height: 12),
                  ],
                  if (upcoming.isEmpty && tba.isEmpty && completed.isNotEmpty) ...[
                    CuGroupedCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: CuPalette.green(context).withValues(
                                alpha: CuPalette.isDark(context) ? 0.22 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 20,
                              color: CuPalette.green(context),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'All exams completed',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: CuPalette.label(context),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${completed.length} ${completed.length == 1 ? 'paper' : 'papers'} finished this cycle',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: CuPalette.secondaryLabel(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (upcoming.isNotEmpty) ...[
                    const CuSectionHeader(
                      title: 'UPCOMING',
                      padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
                    ),
                    for (var i = 0; i < upcoming.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _ExamCard(
                        item: upcoming[i],
                        roomMatch: roomMatches[examMatchKey(upcoming[i].entry)],
                        isNextExam: i == 0,
                        isCompleted: false,
                      ),
                    ],
                  ],
                  if (tba.isNotEmpty) ...[
                    CuSectionHeader(
                      title: 'DATE TBA',
                      padding: EdgeInsets.fromLTRB(
                        4,
                        upcoming.isNotEmpty ? 20 : 6,
                        4,
                        8,
                      ),
                    ),
                    for (var i = 0; i < tba.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _ExamCard(
                        item: tba[i],
                        roomMatch: roomMatches[examMatchKey(tba[i].entry)],
                        isNextExam: false,
                        isCompleted: false,
                      ),
                    ],
                  ],
                  if (completed.isNotEmpty) ...[
                    CuSectionHeader(
                      title: 'COMPLETED',
                      padding: EdgeInsets.fromLTRB(
                        4,
                        (upcoming.isNotEmpty || tba.isNotEmpty) ? 22 : 12,
                        4,
                        8,
                      ),
                    ),
                    for (var i = 0; i < completed.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _ExamCard(
                        item: completed[i],
                        roomMatch: roomMatches[examMatchKey(completed[i].entry)],
                        isNextExam: false,
                        isCompleted: true,
                      ),
                    ],
                  ],
                ],
              ),
      ),
    );
  }
}

class _ImportantMessagesCard extends StatefulWidget {
  const _ImportantMessagesCard({required this.messages});
  final List<String> messages;

  @override
  State<_ImportantMessagesCard> createState() => _ImportantMessagesCardState();
}

class _ImportantMessagesCardState extends State<_ImportantMessagesCard> {
  bool _expanded = false;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final examMsgs = widget.messages.where(isExamRelatedMessage).toList();
    final visible = _showAll
        ? widget.messages
        : (examMsgs.isNotEmpty ? examMsgs : widget.messages);
    final hasOther = examMsgs.isNotEmpty && examMsgs.length < widget.messages.length;
    final orange = CuPalette.orange(context);
    final isDark = CuPalette.isDark(context);

    return CuGroupedCard(
      padding: EdgeInsets.zero,
      radius: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _expanded = !_expanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: orange.withValues(alpha: isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.campaign_rounded, size: 16, color: orange),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Important Messages (${widget.messages.length})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                  if (examMsgs.isNotEmpty) ...[
                    StatusPill(
                      label: '${examMsgs.length} exam',
                      color: orange,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(height: 0.6, color: CuPalette.separator(context)),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasOther) ...[
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: Text('Exam only (${examMsgs.length})'),
                          selected: !_showAll,
                          onSelected: (_) => setState(() => _showAll = false),
                          visualDensity: VisualDensity.compact,
                        ),
                        ChoiceChip(
                          label: Text('All (${widget.messages.length})'),
                          selected: _showAll,
                          onSelected: (_) => setState(() => _showAll = true),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (var i = 0; i < visible.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Divider(
                          height: 0.6,
                          color: CuPalette.separator(context),
                        ),
                      ),
                    Text(
                      visible[i],
                      style: TextStyle(
                        fontSize: 12.8,
                        height: 1.38,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({
    required this.item,
    required this.roomMatch,
    required this.isNextExam,
    required this.isCompleted,
  });

  final _ParsedExam item;
  final ExamRoomMatch? roomMatch;
  final bool isNextExam;
  final bool isCompleted;

  @override
  Widget build(BuildContext context) {
    final e = item.entry;
    final dt = item.start;
    final isDark = CuPalette.isDark(context);
    final blue = CuPalette.blue(context);
    final green = CuPalette.green(context);
    final indigo = CuPalette.indigoColor(context);
    final secondary = CuPalette.secondaryLabel(context);

    final dayText = dt != null ? DateFormat('dd').format(dt) : '--';
    final monthText =
        dt != null ? DateFormat('MMM').format(dt).toUpperCase() : 'TBA';
    final mode = examModeLabel(e);
    final blockChip = (roomMatch != null && roomMatch!.block.isNotEmpty)
        ? roomMatch!.block
        : formatExamBlock(e.room);
    final slotChip = examSlotLabel(e.seatNo);
    final roomChip = roomMatch?.roomChipLabel ?? '';
    final timeLabel = formatExamTime12Hour(e.timeSlot);
    final title = formatExamTitleCase(e.subjectName);
    final showRoomPendingHint =
        !isCompleted && dt != null && roomChip.isEmpty;

    final cardContent = CuGroupedCard(
      padding: const EdgeInsets.fromLTRB(13, 13, 13, 13),
      radius: 18,
      borderColor: isNextExam
          ? blue.withValues(alpha: isDark ? 0.85 : 0.72)
          : CuPalette.cardBorder(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isNextExam && item.dayDiff != null) ...[
            Row(
              children: [
                Text(
                  'NEXT EXAM',
                  style: CuType.kicker.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: blue,
                  ),
                ),
                const Spacer(),
                StatusPill(
                  label: _countdownLabel(item.dayDiff!),
                  color: green,
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 50,
                height: 54,
                decoration: BoxDecoration(
                  color: isCompleted
                      ? CuPalette.secondaryFill(context)
                      : blue.withValues(alpha: isDark ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: isCompleted
                        ? Colors.transparent
                        : blue.withValues(alpha: isDark ? 0.35 : 0.18),
                    width: 0.7,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      dayText,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        letterSpacing: -0.4,
                        color: isCompleted ? secondary : blue,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      monthText,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: isCompleted
                            ? secondary
                            : blue.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.2,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              letterSpacing: -0.2,
                              color: CuPalette.label(context),
                            ),
                          ),
                        ),
                        if (isCompleted) ...[
                          const SizedBox(width: 6),
                          StatusPill(label: 'Completed ✓', color: green),
                        ] else if (!isNextExam && item.dayDiff != null) ...[
                          const SizedBox(width: 6),
                          StatusPill(
                            label: _countdownLabel(item.dayDiff!),
                            color: blue,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 13.5,
                          color: secondary,
                        ),
                        Text(
                          timeLabel,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: secondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (e.subjectCode.trim().isNotEmpty)
                          Text(
                            '· ${e.subjectCode.trim()}',
                            style: TextStyle(
                              fontSize: 12,
                              color: CuPalette.tertiaryLabel(context),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (roomChip.isNotEmpty)
                          _MetaChip(
                            icon: Icons.meeting_room_rounded,
                            label: roomChip,
                            color: green,
                          ),
                        if (blockChip.isNotEmpty)
                          _MetaChip(
                            icon: Icons.apartment_rounded,
                            label: blockChip,
                            color: secondary,
                          ),
                        if (slotChip.isNotEmpty)
                          _MetaChip(
                            icon: Icons.tag_rounded,
                            label: slotChip,
                            color: CuPalette.orange(context),
                          ),
                        _MetaChip(
                          icon: mode == 'CBT'
                              ? Icons.laptop_mac_rounded
                              : Icons.edit_note_rounded,
                          label: mode,
                          color: mode == 'CBT' ? indigo : secondary,
                        ),
                      ],
                    ),
                    if (showRoomPendingHint) ...[
                      const SizedBox(height: 7),
                      Text(
                        'Room shared 1–2 days before exam',
                        style: TextStyle(
                          fontSize: 11.2,
                          color: CuPalette.tertiaryLabel(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return isCompleted
        ? Opacity(opacity: 0.72, child: cardContent)
        : cardContent;
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.2,
              fontWeight: FontWeight.w600,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
