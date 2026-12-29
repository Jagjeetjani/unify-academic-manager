import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/cached_student_avatar.dart';
import '../../core/widgets/code128_barcode.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import 'campus_shared.dart';

/// Strips redundant CUIMS course-code prefixes such as `"CS201::"` from program labels.
String cleanProgramLabel(String raw) => raw
    .trim()
    .replaceFirst(RegExp(r'^[A-Za-z0-9._-]+::\s*'), '')
    .trim();

/// Pushed Apple Wallet-style 3D flip Student Digital ID & Faculty Mentor pass.
class ProfileIdCardPage extends ConsumerStatefulWidget {
  const ProfileIdCardPage({super.key});

  @override
  ConsumerState<ProfileIdCardPage> createState() => _ProfileIdCardPageState();
}

class _ProfileIdCardPageState extends ConsumerState<ProfileIdCardPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flipCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  );
  late final Animation<double> _flipAnim = CurvedAnimation(
    parent: _flipCtrl,
    curve: Curves.easeInOutCubic,
  );
  bool _showBack = false;
  bool _revealUid = false;

  @override
  void dispose() {
    _flipCtrl.dispose();
    super.dispose();
  }

  void _toggleFlip() {
    HapticFeedback.lightImpact();
    setState(() => _showBack = !_showBack);
    if (isReducedMotion(context)) {
      _flipCtrl.value = _showBack ? 1.0 : 0.0;
      return;
    }
    if (_showBack) {
      _flipCtrl.forward();
    } else {
      _flipCtrl.reverse();
    }
  }

  void _copy(String label, String value) {
    if (value.trim().isEmpty) return;
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: value.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final p = state.snapshot?.profile;
    final hostel = state.snapshot?.hostel;
    final hideValues = state.preferences.hideCgpa;
    final bottomPad = 28 + MediaQuery.paddingOf(context).bottom;

    final cleanProgram = p != null ? cleanProgramLabel(p.program) : '';
    final frontFace = p == null
        ? null
        : RepaintBoundary(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: _StudentFrontPass(
                profile: p,
                masked: hideValues && !_revealUid,
                onToggleReveal: () {
                  if (!hideValues) return;
                  HapticFeedback.selectionClick();
                  setState(() => _revealUid = !_revealUid);
                },
              ),
            ),
          );
    final backFace = p == null
        ? null
        : RepaintBoundary(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: _MentorBackPass(
                profile: p,
                onCall: () => openCampusExternal(
                  context,
                  'tel:${p.mentorPhone}',
                ),
                onEmail: () => openCampusExternal(
                  context,
                  'mailto:${p.mentorEmail}',
                ),
                onCopyEmail: () => _copy('Mentor email', p.mentorEmail),
                onCopyUid: () => _copy('UID', p.uid),
                onRefresh: () => ref
                    .read(appControllerProvider.notifier)
                    .refreshSectionNow('profile'),
              ),
            ),
          );

    return Scaffold(
      appBar: AppBar(
        leadingWidth: 96,
        leading: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: CuPalette.blue(context),
            padding: const EdgeInsets.only(left: 8),
            alignment: Alignment.centerLeft,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.chevron_left_rounded, size: 22),
          label: const Text(
            'Back',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
        ),
        centerTitle: true,
        title: const Text('Digital ID'),
        actions: [
          IconButton(
            tooltip: _showBack ? 'Show Student ID' : 'Flip for Mentor',
            onPressed: p == null ? null : _toggleFlip,
            icon: Icon(
              Icons.flip_rounded,
              color: CuPalette.blue(context),
            ),
          ),
        ],
      ),
      body: p == null
          ? const EmptyHint(
              icon: Icons.badge_outlined,
              title: 'No profile',
              subtitle: 'Sync first.',
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
              children: [
                // 3D Flip Apple Wallet Pass: both faces stay mounted in RepaintBoundary
                // so avatars never unmount or flicker across taps or rotation.
                Hero(
                  tag: 'unify-digital-id-card',
                  flightShuttleBuilder: (ctx, anim, dir, fromCtx, toCtx) =>
                      Material(
                    color: Colors.transparent,
                    child: toCtx.widget,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: GestureDetector(
                      onTap: _toggleFlip,
                      child: AnimatedBuilder(
                        animation: _flipAnim,
                        builder: (_, __) {
                          final v = _flipAnim.value;
                          final angle = v * math.pi;
                          final showingBack = angle >= math.pi / 2;
                          final sheenAlpha = math.sin(v * math.pi) * 0.22;
                          final sheenOffset = -1.4 + (v * 2.8);

                          return Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.identity()
                              ..setEntry(3, 2, 0.0012)
                              ..rotateY(angle),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                IgnorePointer(
                                  ignoring: showingBack,
                                  child: Opacity(
                                    key: const ValueKey('digital-id-front-opacity'),
                                    opacity: showingBack ? 0.0 : 1.0,
                                    child: frontFace!,
                                  ),
                                ),
                                IgnorePointer(
                                  ignoring: !showingBack,
                                  child: Opacity(
                                    key: const ValueKey('digital-id-back-opacity'),
                                    opacity: showingBack ? 1.0 : 0.0,
                                    child: Transform(
                                      alignment: Alignment.center,
                                      transform: Matrix4.rotationY(math.pi),
                                      child: backFace!,
                                    ),
                                  ),
                                ),
                                if (sheenAlpha > 0.005)
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(22),
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment(sheenOffset - 0.5, -1),
                                              end: Alignment(sheenOffset + 0.5, 1),
                                              colors: [
                                                Colors.white.withValues(alpha: 0),
                                                Colors.white.withValues(alpha: sheenAlpha),
                                                Colors.white.withValues(alpha: 0),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Flip hint pill
                Center(
                  child: GestureDetector(
                    onTap: _toggleFlip,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: CuPalette.secondaryFill(context),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.touch_app_outlined,
                            size: 14,
                            color: CuPalette.secondaryLabel(context),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _showBack
                                  ? 'Tap card to flip back to Student ID'
                                  : 'Tap card to flip for Mentor details',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: CuPalette.secondaryLabel(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                if (!_showBack) ...[
                  const CuSectionHeader(
                    title: 'Quick Details',
                    padding: EdgeInsets.fromLTRB(4, 22, 4, 8),
                  ),
                  CuInsetGroupedList(
                    dividerIndent: 14,
                    children: [
                      if (cleanProgram.isNotEmpty)
                        _DetailRow(label: 'Program', value: cleanProgram),
                      if (hostel != null && hostel.isAllocated)
                        _DetailRow(
                          label: 'Hostel / Room',
                          value: [
                            if (hostel.hostelName.trim().isNotEmpty)
                              hostel.hostelName.trim(),
                            if (hostel.roomNo.trim().isNotEmpty)
                              hostel.roomNo.trim(),
                          ].join(' · '),
                        ),
                      if (p.email.trim().isNotEmpty)
                        _DetailRow(
                          label: 'University Email',
                          value: p.email.trim(),
                          singleLineFit: true,
                          labelWidth: 104,
                          onTap: () => _copy('Email', p.email),
                          trailingIcon: Icons.copy_rounded,
                        ),
                      if (p.phone.trim().isNotEmpty)
                        _DetailRow(label: 'Phone', value: p.phone.trim()),
                      if (p.validUpto.trim().isNotEmpty)
                        _DetailRow(
                          label: 'Valid Upto',
                          value: p.validUpto.trim(),
                        ),
                    ],
                  ),
                ] else ...[
                  const CuSectionHeader(
                    title: 'Academic Support',
                    padding: EdgeInsets.fromLTRB(4, 22, 4, 8),
                  ),
                  CuInsetGroupedList(
                    dividerIndent: 14,
                    children: [
                      if (p.branch.trim().isNotEmpty)
                        _DetailRow(label: 'Department', value: p.branch.trim()),
                      if (p.batch.trim().isNotEmpty)
                        _DetailRow(label: 'Batch', value: p.batch.trim()),
                      if (p.section.trim().isNotEmpty)
                        _DetailRow(label: 'Section', value: p.section.trim()),
                      if (p.registrationNo.trim().isNotEmpty)
                        _DetailRow(
                          label: 'Registration No.',
                          value: p.registrationNo.trim(),
                          onTap: () => _copy('Registration No.', p.registrationNo),
                          trailingIcon: Icons.copy_rounded,
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

class _StudentFrontPass extends StatelessWidget {
  const _StudentFrontPass({
    required this.profile,
    required this.masked,
    required this.onToggleReveal,
  });

  final StudentProfile profile;
  final bool masked;
  final VoidCallback onToggleReveal;

  @override
  Widget build(BuildContext context) {
    final cleanSem = profile.semester.trim();
    final showSem = cleanSem.isNotEmpty && cleanSem != '0';
    final meta = <(String, String, int)>[
      if (showSem) ('SEMESTER', cleanSem, 2),
      if (profile.section.trim().isNotEmpty)
        ('SECTION', profile.section.trim(), 5),
      if (profile.batch.trim().isNotEmpty)
        ('BATCH', profile.batch.trim(), 3)
      else
        ('STATUS', 'Active', 3),
    ];
    final displayUid = masked
        ? (profile.uid.length > 4
            ? '••••${profile.uid.substring(profile.uid.length - 4)}'
            : '••••••')
        : profile.uid;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xFF1C1C1E), Color(0xFF262A34)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.8,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x30000000),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'UNIFY · STUDENT ID',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF30D158).withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.circle, size: 6, color: Color(0xFF30D158)),
                    SizedBox(width: 4),
                    Text(
                      'ACTIVE',
                      style: TextStyle(
                        color: Color(0xFF30D158),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              CachedStudentAvatar(
                name: profile.name,
                photoBase64: profile.photoBase64,
                photoUrl: profile.photoUrl,
                size: 52,
                fallbackBgColor: const Color(0xFF0A84FF).withValues(alpha: 0.25),
                fontSize: 17,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    GestureDetector(
                      onTap: onToggleReveal,
                      child: Text(
                        displayUid,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (cleanProgramLabel(profile.program).isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        cleanProgramLabel(profile.program),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.58),
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          if (meta.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                for (var i = 0; i < meta.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    flex: meta[i].$3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          meta[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.45),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            meta[i].$2,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],

          const SizedBox(height: 16),
          // High-contrast pure-white inset barcode strip
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Code128Barcode(
                  data: profile.uid,
                  height: 44,
                  quietZoneModules: 6,
                ),
                const SizedBox(height: 4),
                Text(
                  profile.uid,
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MentorBackPass extends StatelessWidget {
  const _MentorBackPass({
    required this.profile,
    required this.onCall,
    required this.onEmail,
    required this.onCopyEmail,
    required this.onCopyUid,
    required this.onRefresh,
  });

  final StudentProfile profile;
  final VoidCallback onCall;
  final VoidCallback onEmail;
  final VoidCallback onCopyEmail;
  final VoidCallback onCopyUid;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final hasMentor = profile.mentorName.trim().isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [Color(0xFF1C1C1E), Color(0xFF232938)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        border: Border.all(
          color: const Color(0xFF0A84FF).withValues(alpha: 0.35),
          width: 0.8,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x30000000),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'UNIFY · ADVISOR',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A84FF).withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'FACULTY MENTOR',
                  style: TextStyle(
                    color: Color(0xFF0A84FF),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          if (!hasMentor) ...[
            const Text(
              'Mentor details not synced yet',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Refresh your profile from CUIMS to fetch advisor contact info.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _PassActionPill(
                  icon: Icons.refresh_rounded,
                  label: 'Refresh',
                  onTap: onRefresh,
                ),
                _PassActionPill(
                  icon: Icons.copy_rounded,
                  label: 'Copy ID',
                  onTap: onCopyUid,
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                CachedStudentAvatar(
                  name: profile.mentorName,
                  size: 52,
                  fallbackBgColor: const Color(0xFF0A84FF).withValues(alpha: 0.25),
                  fontSize: 17,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.mentorName.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (profile.mentorCabin.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          profile.mentorCabin.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (profile.mentorCabin.trim().isNotEmpty)
              _PassMetaLine(label: 'Cabin', value: profile.mentorCabin.trim()),
            if (profile.mentorEmail.trim().isNotEmpty)
              _PassMetaLine(label: 'Email', value: profile.mentorEmail.trim()),
            if (profile.mentorPhone.trim().isNotEmpty)
              _PassMetaLine(label: 'Phone', value: profile.mentorPhone.trim()),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (profile.mentorPhone.trim().isNotEmpty)
                  _PassActionPill(
                    icon: Icons.call_rounded,
                    label: 'Call',
                    onTap: onCall,
                  ),
                if (profile.mentorEmail.trim().isNotEmpty)
                  _PassActionPill(
                    icon: Icons.mail_rounded,
                    label: 'Email',
                    onTap: onEmail,
                  ),
                _PassActionPill(
                  icon: Icons.copy_rounded,
                  label: profile.mentorEmail.trim().isNotEmpty
                      ? 'Copy Email'
                      : 'Copy ID',
                  onTap: profile.mentorEmail.trim().isNotEmpty
                      ? onCopyEmail
                      : onCopyUid,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PassMetaLine extends StatelessWidget {
  const _PassMetaLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            SizedBox(
              width: 58,
              child: Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.50),
                  fontSize: 12,
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
}

class _PassActionPill extends StatelessWidget {
  const _PassActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: Colors.white),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.onTap,
    this.trailingIcon,
    this.singleLineFit = false,
    this.labelWidth = 116,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final IconData? trailingIcon;
  final bool singleLineFit;
  final double labelWidth;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              SizedBox(
                width: labelWidth,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.8,
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: singleLineFit
                    ? FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          value,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 13.2,
                            fontWeight: FontWeight.w600,
                            color: CuPalette.label(context),
                          ),
                        ),
                      )
                    : Text(
                        value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: CuPalette.label(context),
                        ),
                      ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 6),
                Icon(
                  trailingIcon,
                  size: 15,
                  color: CuPalette.blue(context),
                ),
              ],
            ],
          ),
        ),
      );
}
