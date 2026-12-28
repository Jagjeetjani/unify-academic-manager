import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'campus_shared.dart';

class ProfileIdCardPage extends ConsumerWidget {
  const ProfileIdCardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(appControllerProvider).snapshot?.profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile & Digital ID')),
      body: p == null
          ? const EmptyHint(
              icon: Icons.badge_outlined,
              title: 'No profile',
              subtitle: 'Sync first.',
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(
                      color: CuPalette.brand.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.bolt_rounded, color: CuPalette.brandDark),
                          SizedBox(width: 6),
                          Text(
                            'CHANDIGARH UNIVERSITY',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                            ),
                          ),
                          Spacer(),
                          Text(
                            'STUDENT ID',
                            style: TextStyle(
                              color: CuPalette.brandDark,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          _StudentAvatar(
                            name: p.name,
                            photoBase64: p.photoBase64,
                            photoUrl: p.photoUrl,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  p.uid,
                                  style: const TextStyle(
                                    color: CuPalette.brandDark,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Builder(builder: (_) {
                                  final cleanSem = p.semester.trim();
                                  final showSem =
                                      cleanSem.isNotEmpty && cleanSem != '0';
                                  final parts = [
                                    if (p.section.trim().isNotEmpty)
                                      p.section.trim(),
                                    if (showSem) 'Sem $cleanSem',
                                  ];
                                  return Text(
                                    parts.isEmpty ? '—' : parts.join(' • '),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  );
                                }),
                                if (p.validUpto.isNotEmpty)
                                  Text(
                                    'Valid upto ${p.validUpto}',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 11,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: QrImageView(
                              data: p.uid,
                              size: 64,
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (p.mentorName.isNotEmpty) ...[
                  const SectionHeader(title: 'Faculty Advisor / Mentor'),
                  SurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.mentorName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15.5,
                          ),
                        ),
                        if (p.mentorCabin.isNotEmpty) Text(p.mentorCabin),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (p.mentorPhone.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => openCampusExternal(
                                  context,
                                  'tel:${p.mentorPhone}',
                                ),
                                icon: const Icon(Icons.call_outlined, size: 16),
                                label: const Text('Call'),
                              ),
                            if (p.mentorEmail.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => openCampusExternal(
                                  context,
                                  'mailto:${p.mentorEmail}',
                                ),
                                icon: const Icon(
                                  Icons.email_outlined,
                                  size: 16,
                                ),
                                label: const Text('Email'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                const SectionHeader(title: 'Academic Details'),
                SurfaceCard(
                  child: Column(
                    children: [
                      _InfoRow('Program', p.program),
                      _InfoRow('Branch', p.branch),
                      _InfoRow('Reg No.', p.registrationNo),
                      _InfoRow('Batch', p.batch),
                      _InfoRow('Email', p.email),
                      _InfoRow('Phone', p.phone),
                      _InfoRow('DOB', p.dateOfBirth),
                      _InfoRow('Blood Group', p.bloodGroup),
                      _InfoRow('Address', p.address),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _StudentAvatar extends StatelessWidget {
  const _StudentAvatar({
    required this.name,
    required this.photoBase64,
    required this.photoUrl,
  });

  final String name;
  final String photoBase64;
  final String photoUrl;

  String _initials() {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return 'CU';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Widget _fallback() => CircleAvatar(
        radius: 28,
        backgroundColor: CuPalette.brand.withValues(alpha: 0.25),
        child: Text(
          _initials(),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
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
          return ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Image.memory(
              bytes,
              width: 56,
              height: 56,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _fallback(),
            ),
          );
        }
      } catch (_) {
        return _fallback();
      }
    }
    final url = photoUrl.trim();
    if (url.startsWith('https://')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Image.network(
          url,
          width: 56,
          height: 56,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallback(),
        ),
      );
    }
    return _fallback();
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.k, this.v);
  final String k;
  final String v;

  @override
  Widget build(BuildContext context) {
    if (v.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              k,
              style: TextStyle(
                fontSize: 12.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
