import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  static const _dayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    if (snap == null) {
      return const EmptyHint(
        icon: Icons.school_outlined,
        title: 'No data',
        subtitle: '',
      );
    }

    final isDark = CuPalette.isDark(context);
    final target = state.preferences.targetAttendance;
    final now = DateTime.now();
    final dateKicker = DateFormat('EEEE, MMM d').format(now).toUpperCase();
    final todayKey = _dayShort[now.weekday - 1];
    final todaySlots = snap.timetable
        .where((s) => s.dayOfWeek == todayKey)
        .toList()
      ..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
    final nowMins = now.hour * 60 + now.minute;
    final nextSlot = todaySlots.where((s) => s.endMinutes > nowMins).firstOrNull;
    final isLive = nextSlot != null && nextSlot.startMinutes <= nowMins;

    final stats = computeOverallAttendance(
      subjects: snap.attendance,
      hiddenCodes: state.preferences.hiddenSubjectCodes,
      targetPercent: target,
      subjectGoals: state.preferences.subjectGoals,
    );
    final overallColor = stats.overallPercentage == null
        ? CuPalette.secondaryLabel(context)
        : CuPalette.attendanceColor(stats.overallPercentage!, target, dark: isDark);
    final unread = state.unreadAlertsCount + state.unreadNoticesCount;
    final nextMeal = _nextMeal(state.bundle?.messMenu ?? const [], now);
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

    // CGPA delta trend (latest - previous semester CGPA)
    final results = snap.results;
    final cgpaDelta = results.length >= 2
        ? results.last.cgpa - results[results.length - 2].cgpa
        : null;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () =>
              ref.read(appControllerProvider.notifier).refreshSnapshot(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
            children: [
              // Apple Health-style header
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateKicker,
                          style: CuType.kicker.copyWith(
                            color: CuPalette.secondaryLabel(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Summary',
                          style: CuType.largeTitle.copyWith(
                            color: CuPalette.label(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Refresh',
                    onPressed: state.isSyncing
                        ? null
                        : () => ref
                            .read(appControllerProvider.notifier)
                            .refreshSnapshot(),
                    icon: state.isSyncing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.refresh_rounded,
                            color: CuPalette.blue(context),
                          ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Notices',
                    onPressed: () => context.push('/notices'),
                    icon: Badge(
                      isLabelVisible: unread > 0,
                      backgroundColor: CuPalette.red(context),
                      label: Text('$unread'),
                      child: Icon(
                        Icons.notifications_none_rounded,
                        color: CuPalette.blue(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: () => context.push('/profile'),
                    child: _HeaderAvatar(
                      name: snap.profile.name,
                      photoBase64: snap.profile.photoBase64,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (state.isDemoMode) ...[
                CuGroupedCard(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                  color: CuPalette.blue(context).withValues(alpha: isDark ? 0.18 : 0.10),
                  borderColor: Colors.transparent,
                  radius: 12,
                  onTap: () => context.push('/login'),
                  child: Row(
                    children: [
                      Icon(
                        Icons.science_outlined,
                        size: 15,
                        color: CuPalette.blue(context),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Demo Mode · Sign in to CUIMS',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.blue(context),
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: CuPalette.blue(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // Up Next / Live Now card
              CuGroupedCard(
                padding: const EdgeInsets.all(15),
                onTap: () => context.go('/timetable'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (isLive) ...[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: CuPalette.red(context),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          nextSlot == null
                              ? 'SCHEDULE'
                              : (isLive
                                  ? 'LIVE NOW · ${_fmtDiff(nextSlot.endMinutes - nowMins)} left'
                                  : 'UP NEXT · in ${_fmtDiff(nextSlot.startMinutes - nowMins)}'),
                          style: CuType.kicker.copyWith(
                            color: isLive
                                ? CuPalette.red(context)
                                : CuPalette.secondaryLabel(context),
                          ),
                        ),
                        const Spacer(),
                        if (nextSlot != null)
                          SubjectTypeChip(type: nextSlot.sessionType),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (nextSlot == null)
                      Text(
                        'All done for today',
                        style: CuType.rowTitle.copyWith(
                          fontSize: 17,
                          color: CuPalette.label(context),
                        ),
                      )
                    else ...[
                      Text(
                        nextSlot.subjectName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: CuPalette.label(context),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          '${nextSlot.startTime} – ${nextSlot.endTime}',
                          if (nextSlot.room.isNotEmpty) nextSlot.room,
                          if (nextSlot.teacherName.isNotEmpty) nextSlot.teacherName,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: CuType.rowSubtitle.copyWith(
                          color: CuPalette.secondaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (isLive) ...[
                        const SizedBox(height: 11),
                        CuSlimProgressBar(
                          progress: ((nowMins - nextSlot.startMinutes) /
                                  (nextSlot.endMinutes - nextSlot.startMinutes)
                                      .clamp(1, 300))
                              .clamp(0.0, 1.0),
                          color: CuPalette.red(context),
                          height: 5,
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2-Column Apple Health Metric Grid
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: CuGroupedCard(
                        padding: const EdgeInsets.all(14),
                        onTap: () => context.go('/attendance'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CuAppIconBadge(
                                  icon: Icons.fact_check_rounded,
                                  color: CuPalette.green(context),
                                  size: 26,
                                  iconSize: 15,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Attendance',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: CuPalette.secondaryLabel(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Text(
                              stats.overallPercentage == null
                                  ? '—'
                                  : '${stats.overallPercentage!.toStringAsFixed(1)}%',
                              style: CuType.metric.copyWith(
                                color: CuPalette.label(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${stats.totalEffectiveAttended} / ${stats.totalDelivered} classes',
                              style: TextStyle(
                                fontSize: 12,
                                color: CuPalette.secondaryLabel(context),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 10),
                            StatusPill(
                              label: !stats.hasClasses
                                  ? 'No classes'
                                  : (stats.isOnTrack
                                      ? 'On track'
                                      : '${stats.shortSubjects.length} short'),
                              color: overallColor,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: CuGroupedCard(
                        padding: const EdgeInsets.all(14),
                        onTap: () => context.go('/academics'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CuAppIconBadge(
                                  icon: Icons.school_rounded,
                                  color: CuPalette.indigoColor(context),
                                  size: 26,
                                  iconSize: 15,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'CGPA',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: CuPalette.secondaryLabel(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Text(
                              state.preferences.hideCgpa
                                  ? '•.••'
                                  : (results.isEmpty
                                      ? '—'
                                      : snap.latestCgpa.toStringAsFixed(2)),
                              style: CuType.metric.copyWith(
                                color: CuPalette.label(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              results.isEmpty
                                  ? 'No results yet'
                                  : '${results.length} semester${results.length == 1 ? '' : 's'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: CuPalette.secondaryLabel(context),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (!state.preferences.hideCgpa && cgpaDelta != null)
                              StatusPill(
                                label:
                                    '${cgpaDelta >= 0 ? '+' : ''}${cgpaDelta.toStringAsFixed(2)}',
                                color: cgpaDelta >= 0
                                    ? CuPalette.green(context)
                                    : CuPalette.orange(context),
                              )
                            else
                              StatusPill(
                                label: results.isEmpty
                                    ? 'Pending'
                                    : (state.preferences.hideCgpa
                                        ? 'Hidden'
                                        : 'SGPA ${results.last.sgpa.toStringAsFixed(2)}'),
                                color: CuPalette.indigoColor(context),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Today's Schedule (inset grouped with color-coded left accent bar)
              CuSectionHeader(
                title: "Today's Schedule",
                trailing: TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () => context.go('/timetable'),
                  child: const Text('See All', style: TextStyle(fontSize: 13)),
                ),
                padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
              ),
              if (todaySlots.isEmpty)
                CuGroupedCard(
                  padding: const EdgeInsets.all(15),
                  child: Text(
                    'No classes scheduled today.',
                    style: CuType.rowSubtitle.copyWith(
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                )
              else
                CuInsetGroupedList(
                  dividerIndent: 26,
                  children: [
                    for (final s in todaySlots)
                      InkWell(
                        onTap: () => context.go('/timetable'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 3.5,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: CuPalette.sessionTypeColor(
                                    s.sessionType,
                                    dark: isDark,
                                  ),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 46,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.startTime,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: CuPalette.label(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      s.endTime,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: CuPalette.secondaryLabel(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.subjectName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: CuType.rowTitle.copyWith(
                                        fontSize: 14.5,
                                        color: CuPalette.label(context),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      [
                                        if (s.room.isNotEmpty) s.room,
                                        if (s.teacherName.isNotEmpty) s.teacherName,
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: CuType.rowSubtitle.copyWith(
                                        fontSize: 12,
                                        color: CuPalette.secondaryLabel(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: CuPalette.tertiaryLabel(context),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),

              // Compact footer card (Next Meal / Unread Notices)
              const SizedBox(height: 14),
              CuInsetGroupedList(
                dividerIndent: 52,
                children: [
                  if (nextMeal != null)
                    ListTile(
                      dense: true,
                      onTap: () => context.push('/hostel'),
                      leading: CuAppIconBadge(
                        icon: Icons.restaurant_menu_rounded,
                        color: CuPalette.orange(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      title: Text(
                        nextMeal.$1,
                        style: CuType.rowTitle.copyWith(fontSize: 14.5),
                      ),
                      subtitle: Text(
                        nextMeal.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: CuType.rowSubtitle.copyWith(
                          fontSize: 12,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ),
                  if (unread > 0)
                    ListTile(
                      dense: true,
                      onTap: () => context.push('/notices'),
                      leading: CuAppIconBadge(
                        icon: Icons.campaign_rounded,
                        color: CuPalette.red(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      title: Text(
                        '$unread unread update${unread == 1 ? '' : 's'}',
                        style: CuType.rowTitle.copyWith(fontSize: 14.5),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _fmtDiff(int m) => m < 60 ? '${m}m' : '${m ~/ 60}h ${m % 60}m';

  static (String, String)? _nextMeal(List<DayMessMenu> menu, DateTime now) {
    if (menu.isEmpty) return null;
    final day = menu
            .where((m) => m.dayOfWeek == _dayShort[now.weekday - 1])
            .firstOrNull ??
        menu.first;
    final mins = now.hour * 60 + now.minute;
    if (mins < 570) return ('Breakfast', day.breakfast);
    if (mins < 870) return ('Lunch', day.lunch);
    if (mins < 1095) return ('Snacks', day.snacks);
    return ('Dinner', day.dinner);
  }
}

class _HeaderAvatar extends StatelessWidget {
  const _HeaderAvatar({required this.name, required this.photoBase64});
  final String name;
  final String photoBase64;

  String _initials() {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'CU';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _fallback(BuildContext context) => CircleAvatar(
        radius: 17,
        backgroundColor: CuPalette.indigoColor(context),
        child: Text(
          _initials(),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final b64 = photoBase64.trim();
    if (b64.isNotEmpty) {
      try {
        final cleaned = b64.contains(',') ? b64.split(',').last : b64;
        final Uint8List bytes = base64Decode(cleaned);
        if (bytes.isNotEmpty) {
          return ClipOval(
            child: Image.memory(
              bytes,
              width: 34,
              height: 34,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(context),
            ),
          );
        }
      } catch (_) {
        return _fallback(context);
      }
    }
    return _fallback(context);
  }
}
