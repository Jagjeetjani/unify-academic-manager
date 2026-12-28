import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../shell/main_shell.dart';

class MoreHubPage extends ConsumerWidget {
  const MoreHubPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final snap = state.snapshot;
    final profile = snap?.profile;
    final hostel = snap?.hostel;
    final unread = state.unreadAlertsCount + state.unreadNoticesCount;
    final bottomPad = kFloatingDockClearance + MediaQuery.paddingOf(context).bottom;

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

            // Apple Wallet-style Layered Pass Stack
            if (profile != null)
              _WalletPassStack(
                name: profile.name,
                uid: profile.uid,
                subtitle: profile.program.isNotEmpty
                    ? profile.program
                    : profile.section,
                photoBase64: profile.photoBase64,
                showMessPass: hostel?.isAllocated == true,
                onTapId: () => context.push('/profile'),
                onTapMess: () => context.push('/mess-barcode'),
              ),

            CuSectionHeader(
              title: 'Academics',
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
            ),
            CuInsetGroupedList(
              dividerIndent: 58,
              children: [
                _SettingsRow(
                  icon: Icons.auto_graph_rounded,
                  badgeColor: CuPalette.indigoColor(context),
                  title: 'Bunk Predictor',
                  onTap: () => context.push('/predictor'),
                ),
                _SettingsRow(
                  icon: Icons.event_available_rounded,
                  badgeColor: CuPalette.orange(context),
                  title: 'Date Sheet',
                  trailingText: (snap?.dateSheet.length ?? 0) > 0
                      ? '${snap!.dateSheet.length}'
                      : null,
                  onTap: () => context.push('/datesheet'),
                ),
                _SettingsRow(
                  icon: Icons.menu_book_rounded,
                  badgeColor: CuPalette.purple(context),
                  title: 'Courses & Plans',
                  trailingText: (snap?.courses.length ?? 0) > 0
                      ? '${snap!.courses.length}'
                      : null,
                  onTap: () => context.push('/courses'),
                ),
                _SettingsRow(
                  icon: Icons.task_alt_rounded,
                  badgeColor: CuPalette.green(context),
                  title: 'Tasks & Notes',
                  trailingText: state.pendingTasksCount > 0
                      ? '${state.pendingTasksCount}'
                      : null,
                  onTap: () => context.push('/planner'),
                ),
              ],
            ),

            const CuSectionHeader(
              title: 'Campus & Services',
              padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
            ),
            CuInsetGroupedList(
              dividerIndent: 58,
              children: [
                _SettingsRow(
                  icon: Icons.badge_rounded,
                  badgeColor: CuPalette.blue(context),
                  title: 'ID & Mentor',
                  onTap: () => context.push('/profile'),
                ),
                _SettingsRow(
                  icon: Icons.receipt_long_rounded,
                  badgeColor: CuPalette.teal(context),
                  title: 'Fees & Receipts',
                  trailingText: (snap?.feeSummary?.receipts.length ?? 0) > 0
                      ? '${snap!.feeSummary!.receipts.length}'
                      : null,
                  onTap: () => context.push('/fees'),
                ),
                _SettingsRow(
                  icon: Icons.restaurant_menu_rounded,
                  badgeColor: CuPalette.orange(context),
                  title: 'Hostel & Mess',
                  onTap: () => context.push('/hostel'),
                ),
                _SettingsRow(
                  icon: Icons.event_note_rounded,
                  badgeColor: CuPalette.blue(context),
                  title: 'Leaves',
                  onTap: () => context.push('/leaves'),
                ),
                _SettingsRow(
                  icon: Icons.notifications_rounded,
                  badgeColor: CuPalette.red(context),
                  title: 'Notices & Alerts',
                  badgeCount: unread,
                  onTap: () => context.push('/notices'),
                ),
                _SettingsRow(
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
              title: 'App',
              padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
            ),
            CuInsetGroupedList(
              dividerIndent: 58,
              children: [
                _SettingsRow(
                  icon: Icons.settings_rounded,
                  badgeColor: const Color(0xFF8E8E93),
                  title: 'Settings',
                  trailingText: 'Theme · OCR · Lock',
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

class _WalletPassStack extends StatelessWidget {
  const _WalletPassStack({
    required this.name,
    required this.uid,
    required this.subtitle,
    required this.photoBase64,
    required this.showMessPass,
    required this.onTapId,
    required this.onTapMess,
  });

  final String name;
  final String uid;
  final String subtitle;
  final String photoBase64;
  final bool showMessPass;
  final VoidCallback onTapId;
  final VoidCallback onTapMess;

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
              width: 38,
              height: 38,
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
        radius: 19,
        backgroundColor: Colors.white.withValues(alpha: 0.16),
        child: Text(
          _initials(),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final idCard = GestureDetector(
      onTap: onTapId,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(16, 15, 16, showMessPass ? 34 : 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            colors: [Color(0xFF1F2A44), Color(0xFF0E1424)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.12),
            width: 0.6,
          ),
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
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [
                      if (uid.isNotEmpty) uid,
                      if (subtitle.isNotEmpty) subtitle,
                    ].join(' · '),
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
            const Text(
              'ID PASS',
              style: TextStyle(
                color: Colors.white54,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ),
    );

    if (!showMessPass) return idCard;

    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            idCard,
            Positioned(
              left: 0,
              right: 0,
              bottom: -28,
              child: GestureDetector(
                onTap: onTapMess,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x18000000),
                        blurRadius: 14,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.qr_code_2_rounded,
                          color: Colors.black87,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Mess Meal Barcode',
                              style: TextStyle(
                                color: Colors.black,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Tap to open live scanner pass',
                              style: TextStyle(
                                color: Color(0xFF6C6C70),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: CuPalette.info,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Live',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(width: 2),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 10,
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
          ],
        ),
        const SizedBox(height: 28),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.badgeColor,
    required this.title,
    required this.onTap,
    this.trailingText,
    this.badgeCount = 0,
  });

  final IconData icon;
  final Color badgeColor;
  final String title;
  final VoidCallback onTap;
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
                child: Text(
                  title,
                  style: CuType.rowTitle.copyWith(
                    color: CuPalette.label(context),
                  ),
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
