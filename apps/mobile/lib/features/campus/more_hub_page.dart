import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_db/local_db.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../mess/mess_pass_helpers.dart';
import '../mess/mess_pass_sheet.dart';
import '../mess/weekly_mess_menu_sheet.dart';
import '../shell/main_shell.dart';

class MoreHubPage extends ConsumerWidget {
  const MoreHubPage({super.key});

  String _themeLabel(AppThemeChoice choice) => switch (choice) {
        AppThemeChoice.light => 'Light',
        AppThemeChoice.dark => 'Dark',
        AppThemeChoice.amoled => 'AMOLED',
        AppThemeChoice.system => 'System',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final prefs = state.preferences;
    final snap = state.snapshot;
    final profile = snap?.profile;
    final unread = state.unreadAlertsCount + state.unreadNoticesCount;
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;
    final meal = resolveActiveMealWindow(
      DateTime.now(),
      use24Hour: prefs.use24HourTime,
      messMenu: state.messMenu,
    );
    final messSubtitle = prefs.isDayScholar
        ? 'Hostel residents only'
        : (meal.isActive
            ? '${meal.mealName} · ${meal.remainingLabel}${prefs.messMaxBrightness ? ' · Auto-brightness' : ''}'
            : 'Next: ${meal.nextMealLabel} ${meal.nextMealTime}${prefs.messMaxBrightness ? ' · Auto-brightness' : ''}');
    final settingsSubtitle =
        '${_themeLabel(prefs.themeChoice)} · ${prefs.use24HourTime ? '24h' : '12h'} · Sync & Backup';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
          children: [
            Text(
              'Campus',
              style: CuType.largeTitle.copyWith(
                color: CuPalette.label(context),
              ),
            ),
            const SizedBox(height: 14),

            // Card 1 — Digital ID Preview (clean, standalone, zero overlap)
            if (profile != null) ...[
              _DigitalIdPreviewCard(
                name: profile.name,
                uid: profile.uid,
                program: profile.program.isNotEmpty
                    ? profile.program
                    : profile.section,
                photoBase64: profile.photoBase64,
                masked: prefs.hideCgpa,
                onTap: () => context.push('/profile'),
              ),
              const SizedBox(height: 12),
            ],

            // Card 2 — Mess QR Pass Card (hidden for Day Scholars to match MainShell dock)
            if (!prefs.isDayScholar)
              CuGroupedCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                radius: 16,
                onTap: () => showMessPassSheet(context),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: CuPalette.blue(context).withValues(
                          alpha: CuPalette.isDark(context) ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.qr_code_2_rounded,
                        color: CuPalette.blue(context),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Mess QR Pass',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: CuType.rowTitle.copyWith(
                              fontSize: 15.5,
                              color: CuPalette.label(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            messSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: CuPalette.blue(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'Show QR',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            const CuSectionHeader(
              title: 'Academics & Campus',
              padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
            ),
            CuInsetGroupedList(
              dividerIndent: 58,
              children: [
                _CampusRow(
                  icon: Icons.event_available_rounded,
                  badgeColor: CuPalette.orange(context),
                  title: 'Datesheet & Exams',
                  trailingText: (snap?.dateSheet.length ?? 0) > 0
                      ? '${snap!.dateSheet.length}'
                      : null,
                  onTap: () => context.push('/datesheet'),
                ),
                _CampusRow(
                  icon: Icons.event_note_rounded,
                  badgeColor: CuPalette.blue(context),
                  title: 'Duty & Medical Leaves',
                  onTap: () => context.push('/leaves'),
                ),
                _CampusRow(
                  icon: Icons.notifications_rounded,
                  badgeColor: CuPalette.red(context),
                  title: 'Campus Notices',
                  badgeCount: unread,
                  onTap: () => context.push('/notices'),
                ),
                _CampusRow(
                  icon: Icons.restaurant_rounded,
                  badgeColor: CuPalette.orange(context),
                  title: 'Weekly Mess Menu',
                  subtitle: state.messMenu?.weekOf.isNotEmpty == true
                      ? 'Week of ${state.messMenu!.weekOf}'
                      : 'View daily meals',
                  onTap: () => showWeeklyMessMenuSheet(context),
                ),
                _CampusRow(
                  icon: Icons.receipt_long_rounded,
                  badgeColor: CuPalette.teal(context),
                  title: 'Fees & Receipts',
                  trailingText: (snap?.feeSummary?.receipts.length ?? 0) > 0
                      ? '${snap!.feeSummary!.receipts.length}'
                      : null,
                  onTap: () => context.push('/fees'),
                ),
              ],
            ),

            const CuSectionHeader(
              title: 'More Tools',
              padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
            ),
            CuInsetGroupedList(
              dividerIndent: 58,
              children: [
                _CampusRow(
                  icon: Icons.auto_graph_rounded,
                  badgeColor: CuPalette.indigoColor(context),
                  title: 'Bunk Predictor',
                  onTap: () => context.push('/predictor'),
                ),
                _CampusRow(
                  icon: Icons.menu_book_rounded,
                  badgeColor: CuPalette.purple(context),
                  title: 'Courses & Plans',
                  trailingText: (snap?.courses.length ?? 0) > 0
                      ? '${snap!.courses.length}'
                      : null,
                  onTap: () => context.push('/courses'),
                ),
                _CampusRow(
                  icon: Icons.restaurant_menu_rounded,
                  badgeColor: CuPalette.orange(context),
                  title: 'Hostel & Mess',
                  onTap: () => context.push('/hostel'),
                ),
                _CampusRow(
                  icon: Icons.task_alt_rounded,
                  badgeColor: CuPalette.green(context),
                  title: 'Tasks & Notes',
                  trailingText: state.pendingTasksCount > 0
                      ? '${state.pendingTasksCount}'
                      : null,
                  onTap: () => context.push('/planner'),
                ),
                _CampusRow(
                  icon: Icons.public_rounded,
                  badgeColor: CuPalette.indigoColor(context),
                  title: 'MOOC Directory',
                  trailingText: (snap?.moocCoordinators.length ?? 0) > 0
                      ? '${snap!.moocCoordinators.length}'
                      : null,
                  onTap: () => context.push('/moocs'),
                ),
              ],
            ),

            const CuSectionHeader(
              title: 'Preferences',
              padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
            ),
            CuInsetGroupedList(
              dividerIndent: 58,
              children: [
                _CampusRow(
                  icon: Icons.settings_rounded,
                  badgeColor: const Color(0xFF8E8E93),
                  title: 'Settings',
                  subtitle: settingsSubtitle,
                  onTap: () => context.push('/settings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DigitalIdPreviewCard extends StatelessWidget {
  const _DigitalIdPreviewCard({
    required this.name,
    required this.uid,
    required this.program,
    required this.photoBase64,
    required this.masked,
    required this.onTap,
  });

  final String name;
  final String uid;
  final String program;
  final String photoBase64;
  final bool masked;
  final VoidCallback onTap;

  String _initials() {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return 'CU';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _avatar() {
    final b64 = photoBase64.trim();
    if (b64.isNotEmpty) {
      try {
        final cleaned = b64.contains(',') ? b64.split(',').last : b64;
        final Uint8List bytes = base64Decode(cleaned);
        if (bytes.isNotEmpty) {
          return ClipOval(
            child: Image.memory(
              bytes,
              width: 44,
              height: 44,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(),
            ),
          );
        }
      } catch (_) {
        return _fallback();
      }
    }
    return _fallback();
  }

  Widget _fallback() => CircleAvatar(
        radius: 22,
        backgroundColor: Colors.white.withValues(alpha: 0.16),
        child: Text(
          _initials(),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final displayUid = masked
        ? (uid.length > 4 ? '••••${uid.substring(uid.length - 4)}' : '••••••')
        : uid;
    final meta = [
      if (displayUid.isNotEmpty) displayUid,
      if (program.trim().isNotEmpty) program.trim(),
    ].join(' · ');

    return Hero(
      tag: 'unify-digital-id-card',
      flightShuttleBuilder: (ctx, anim, dir, fromCtx, toCtx) => Material(
        color: Colors.transparent,
        child: toCtx.widget,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Ink(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                colors: [Color(0xFF1C1C1E), Color(0xFF262A34)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
                width: 0.7,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x22000000),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                _avatar(),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 12,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5.5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'ID Pass',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CampusRow extends StatelessWidget {
  const _CampusRow({
    required this.icon,
    required this.badgeColor,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailingText,
    this.badgeCount = 0,
  });

  final IconData icon;
  final Color badgeColor;
  final String title;
  final VoidCallback onTap;
  final String? subtitle;
  final String? trailingText;
  final int badgeCount;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              CuAppIconBadge(icon: icon, color: badgeColor),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CuType.rowTitle.copyWith(
                        color: CuPalette.label(context),
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 1.5),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (badgeCount > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: StatusPill(
                    label: '$badgeCount',
                    color: CuPalette.red(context),
                  ),
                )
              else if (trailingText != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    trailingText!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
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
      );
}
