import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../dashboard/home_context_resolver.dart';
import '../timetable/timetable_helpers.dart';
import 'campus_shared.dart';

const _kExamAcronyms = <String>{
  'II',
  'III',
  'IV',
  'VI',
  'VII',
  'VIII',
  'AI',
  'ML',
  'DL',
  'OS',
  'DBMS',
  'OOP',
  'OOPS',
  'CBT',
  'SQL',
  'DSA',
  'IOT',
  'CN',
  'SE',
  'COA',
  'UI',
  'UX',
  'API',
  'HTML',
  'CSS',
  'PHP',
  'AWS',
  'NLP',
  'CV',
  'LAB',
};

const _kLowerConnectors = <String>{
  'of',
  'and',
  'in',
  'for',
  'to',
  'with',
  'on',
  'by',
  'at',
  'a',
  'an',
};

/// Formats ALL CAPS CUIMS exam names into crisp Title Case while preserving
/// common academic acronyms (`II`, `III`, `AI`, `ML`, `OS`, `DBMS`, `OOP`, `CBT`).
String formatExamTitleCase(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final words = trimmed.split(RegExp(r'\s+'));
  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final cleanUpper = w.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (_kExamAcronyms.contains(cleanUpper)) {
      out.add(w.toUpperCase());
      continue;
    }
    final lower = w.toLowerCase();
    if (i > 0 && _kLowerConnectors.contains(lower)) {
      out.add(lower);
      continue;
    }
    // Preserve hyphenated sub-parts cleanly (e.g. "OBJECT-ORIENTED").
    final parts = w.split('-').map((p) {
      if (p.isEmpty) return p;
      final pu = p.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
      if (_kExamAcronyms.contains(pu)) return p.toUpperCase();
      if (p.length == 1) return p.toUpperCase();
      return '${p[0].toUpperCase()}${p.substring(1).toLowerCase()}';
    }).join('-');
    out.add(parts);
  }
  return out.join(' ');
}

/// Formats raw exam timeSlot values cleanly into 12-hour format (`9:30 AM – 12:30 PM`).
String formatExamTime12Hour(String timeSlot) {
  final raw = timeSlot.trim();
  if (raw.isEmpty) return 'Time TBA';
  final parts = raw.split(RegExp(r'\s*[-–—]\s*|\s+to\s+', caseSensitive: false));
  final cleanParts = parts.where((p) => p.trim().isNotEmpty).toList();
  if (cleanParts.length >= 2) {
    final s = formatClassTime(cleanParts[0].trim(), use24Hour: false);
    final e = formatClassTime(cleanParts[1].trim(), use24Hour: false);
    return '$s – $e';
  }
  return formatClassTime(raw, use24Hour: false);
}

/// Detects `CBT` vs `Written` from room, category, or subject metadata.
String examModeLabel(ExamScheduleEntry e) {
  final blob = '${e.room} ${e.category} ${e.subjectName}'.toLowerCase();
  if (blob.contains('cbt') || blob.contains('online')) return 'CBT';
  return 'Written';
}

String _formatExamRoomChip(String rawRoom) {
  final clean = rawRoom.trim();
  if (clean.isEmpty) return '';
  final lower = clean.toLowerCase();
  if (lower.startsWith('room ') || lower.startsWith('block ')) {
    return clean;
  }
  final formatted = formatRoomLabel(clean);
  if (formatted.isEmpty) return '';
  final fLow = formatted.toLowerCase();
  if (fLow.startsWith('room ') || fLow.startsWith('block ')) return formatted;
  return 'Room $formatted';
}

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
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);

    final upcoming = <_ParsedExam>[];
    final completed = <_ParsedExam>[];
    for (final e in exams) {
      final start = HomeContextResolver.parseExamStart(e);
      final dayDiff = start == null
          ? null
          : DateTime(start.year, start.month, start.day)
              .difference(todayDate)
              .inDays;
      final item = _ParsedExam(entry: e, start: start, dayDiff: dayDiff);
      if (dayDiff != null && dayDiff < 0) {
        completed.add(item);
      } else {
        upcoming.add(item);
      }
    }

    // Upcoming nearest-first; completed most-recent-first.
    upcoming.sort((a, b) {
      if (a.start == null && b.start == null) return 0;
      if (a.start == null) return 1;
      if (b.start == null) return -1;
      return a.start!.compareTo(b.start!);
    });
    completed.sort((a, b) {
      if (a.start == null && b.start == null) return 0;
      if (a.start == null) return 1;
      if (b.start == null) return -1;
      return b.start!.compareTo(a.start!);
    });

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
                children: const [
                  SizedBox(height: 120),
                  EmptyHint(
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
                  if (upcoming.isEmpty && completed.isNotEmpty) ...[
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
                        isNextExam: i == 0,
                        isCompleted: false,
                      ),
                    ],
                  ],
                  if (completed.isNotEmpty) ...[
                    CuSectionHeader(
                      title: 'COMPLETED',
                      padding: EdgeInsets.fromLTRB(
                        4,
                        upcoming.isNotEmpty ? 22 : 12,
                        4,
                        8,
                      ),
                    ),
                    for (var i = 0; i < completed.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _ExamCard(
                        item: completed[i],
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

class _ExamCard extends StatelessWidget {
  const _ExamCard({
    required this.item,
    required this.isNextExam,
    required this.isCompleted,
  });

  final _ParsedExam item;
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
    final roomChip = _formatExamRoomChip(e.room);
    final seatChip =
        e.seatNo.trim().isNotEmpty ? 'Seat ${e.seatNo.trim()}' : '';
    final timeLabel = formatExamTime12Hour(e.timeSlot);
    final title = formatExamTitleCase(e.subjectName);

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
              // Left rounded-square calendar date badge (01 / DEC)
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
                        color: isCompleted ? secondary : blue.withValues(alpha: 0.85),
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
                            icon: Icons.meeting_room_outlined,
                            label: roomChip,
                            color: secondary,
                          ),
                        if (seatChip.isNotEmpty)
                          _MetaChip(
                            icon: Icons.event_seat_outlined,
                            label: seatChip,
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
