import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

Future<void> _openExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'https' && uri.scheme != 'tel' && uri.scheme != 'mailto')) {
    return;
  }
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

// Helper for automatic one-shot on-demand section fetch on first visit when empty.
class _LazySection extends ConsumerStatefulWidget {
  const _LazySection({required this.section, required this.child});
  final String section;
  final Widget child;

  @override
  ConsumerState<_LazySection> createState() => _LazySectionState();
}

class _LazySectionState extends ConsumerState<_LazySection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(appControllerProvider.notifier).ensureSectionLoaded(widget.section);
      }
    });
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () =>
            ref.read(appControllerProvider.notifier).refreshSectionNow(widget.section),
        child: widget.child,
      );
}

// 1. Exam Date Sheet
class DateSheetPage extends ConsumerWidget {
  const DateSheetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exams = ref.watch(appControllerProvider).snapshot?.dateSheet ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Exam Date Sheet'),
        actions: [
          if (exams.isNotEmpty)
            IconButton(
              tooltip: 'Export exams .ics',
              onPressed: () => Share.share(
                IcsExporter.exportDateSheet(exams),
                subject: 'CU Pulse Exam Date Sheet (.ics)',
              ),
              icon: const Icon(Icons.ios_share_rounded),
            ),
        ],
      ),
      body: _LazySection(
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
            : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: exams.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final e = exams[i];
                final dt = DateTime.tryParse(e.date);
                final now = DateTime.now();
                final todayDate = DateTime(now.year, now.month, now.day);
                final daysLeft = dt == null
                    ? null
                    : DateTime(dt.year, dt.month, dt.day).difference(todayDate).inDays;
                return SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.category, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: CuPalette.warning)),
                            const SizedBox(height: 3),
                            Text(e.subjectName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                            const SizedBox(height: 2),
                            Text('${e.date} • ${e.timeSlot}', style: const TextStyle(fontSize: 12.5)),
                            Text(
                              'Room ${e.room}${e.seatNo.isNotEmpty ? " • Seat ${e.seatNo}" : ""}',
                              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      if (daysLeft != null && daysLeft >= 0)
                        StatusPill(label: '${daysLeft}d left', color: CuPalette.info),
                    ],
                  ),
                );
              },
            ),
      ),
    );
  }
}

// 2. Courses & Syllabus Plans
class CoursesPage extends ConsumerWidget {
  const CoursesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = ref.watch(appControllerProvider).snapshot?.courses ?? const [];
    final totalCredits = courses.fold(0.0, (s, c) => s + c.credits);
    return Scaffold(
      appBar: AppBar(title: const Text('Courses & Plans')),
      body: _LazySection(
        section: 'courses',
        child: courses.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  EmptyHint(
                    icon: Icons.menu_book_rounded,
                    title: 'No courses loaded',
                    subtitle: 'Pull to refresh to view enrolled courses and syllabus.',
                  ),
                ],
              )
            : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Text('${courses.length} Enrolled Courses', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      StatusPill(label: '${totalCredits.toStringAsFixed(1)} Credits', color: CuPalette.lab),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ...courses.map((c) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SurfaceCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text(c.courseName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${c.courseCode} • ${c.credits} cr • ${c.faculty}'),
                          children: c.syllabusTopics.isEmpty
                              ? [const Padding(padding: EdgeInsets.all(10), child: Text('No syllabus topics listed.'))]
                              : c.syllabusTopics
                                  .map((t) => ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        leading: const Icon(Icons.check_circle_outline, size: 16, color: CuPalette.safe),
                                        title: Text(t),
                                      ))
                                  .toList(),
                        ),
                      ),
                    )),
              ],
            ),
      ),
    );
  }
}

// 3. Fee Statements & Receipts
class FeesPage extends ConsumerWidget {
  const FeesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(appControllerProvider).snapshot;
    final fees = snap?.feeSummary;
    final fmt = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    return Scaffold(
      appBar: AppBar(title: const Text('Fee Statements')),
      body: _LazySection(
        section: 'fees',
        child: fees == null || snap == null
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  EmptyHint(
                    icon: Icons.receipt_long_outlined,
                    title: 'No fee records',
                    subtitle: 'Pull to refresh to check dues and receipts.',
                  ),
                ],
              )
            : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SurfaceCard(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: _FeeCol('Total Demand', fmt.format(fees.totalDemand), Theme.of(context).colorScheme.onSurface)),
                          const SizedBox(width: 8),
                          Expanded(child: _FeeCol('Paid', fmt.format(fees.totalPaid), CuPalette.safe)),
                          const SizedBox(width: 8),
                          Expanded(child: _FeeCol('Balance', fmt.format(fees.balanceDue), fees.balanceDue > 0 ? CuPalette.danger : CuPalette.safe)),
                        ],
                      ),
                      if (fees.dueDate.isNotEmpty) ...[
                        const Divider(height: 20),
                        Text('Status: ${fees.dueDate}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ],
                  ),
                ),
                const SectionHeader(title: 'Payment Receipts'),
                ...fees.receipts.map((r) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SurfaceCard(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r.head, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text('${r.date} • ${r.mode} • ${r.receiptNo}',
                                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(fmt.format(r.amount), style: const TextStyle(fontWeight: FontWeight.w800)),
                                TextButton.icon(
                                  onPressed: () => PdfExportService.shareFeeReceipt(
                                    profile: snap.profile,
                                    receipt: r,
                                  ),
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                                  label: const Text('PDF', style: TextStyle(fontSize: 12)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )),
              ],
            ),
      ),
    );
  }
}

class _FeeCol extends StatelessWidget {
  const _FeeCol(this.label, this.val, this.color);
  final String label;
  final String val;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(val, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: color)),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ],
      );
}

// 4. Hostel Details & Weekly Mess Menu
class HostelMessPage extends ConsumerWidget {
  const HostelMessPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final hostel = state.snapshot?.hostel;
    final menu = state.bundle?.messMenu ?? const [];
    final todayKey = const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][DateTime.now().weekday - 1];

    return Scaffold(
      appBar: AppBar(title: const Text('Hostel & Mess Menu')),
      body: _LazySection(
        section: 'hostel',
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            color: CuPalette.warning.withValues(alpha: 0.12),
            borderColor: CuPalette.warning.withValues(alpha: 0.35),
            onTap: () => context.push('/mess-barcode'),
            child: const Row(
              children: [
                Icon(Icons.qr_code_2_rounded, color: CuPalette.warning, size: 28),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Live Mess Meal Code', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text('Auto-refreshing high-contrast barcode', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_ios_rounded, size: 14),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (hostel != null && hostel.isAllocated)
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(hostel.hostelName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                  const SizedBox(height: 6),
                  Text('Room ${hostel.roomNo} • ${hostel.seaterType} • Block ${hostel.block}'),
                  Text('Mess: ${hostel.messName}'),
                  if (hostel.messTimings.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(hostel.messTimings, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                  if (hostel.wardenName.isNotEmpty) ...[
                    const Divider(height: 20),
                    Row(
                      children: [
                        Expanded(child: Text('Warden: ${hostel.wardenName}')),
                        if (hostel.wardenPhone.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => _openExternal(context, 'tel:${hostel.wardenPhone}'),
                            icon: const Icon(Icons.call_outlined, size: 16),
                            label: const Text('Call'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            )
          else
            const SurfaceCard(child: Text('Day scholar / no hostel allocation found.')),

          SectionHeader(
            title: 'Weekly Mess Menu',
            trailing: Text(
              state.bundle?.messMenuLabel ?? '',
              style: const TextStyle(fontSize: 11),
            ),
          ),
          ...menu.map((m) {
            final isToday = m.dayOfWeek == todayKey;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SurfaceCard(
                borderColor: isToday ? CuPalette.warning : null,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(m.dayOfWeek, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        if (isToday) ...[
                          const SizedBox(width: 8),
                          const StatusPill(label: 'TODAY', color: CuPalette.warning),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    _MealLine('Breakfast', m.breakfast),
                    _MealLine('Lunch', m.lunch),
                    _MealLine('Snacks', m.snacks),
                    _MealLine('Dinner', m.dinner),
                  ],
                ),
              ),
            );
          }),
        ],
        ),
      ),
    );
  }
}

class _MealLine extends StatelessWidget {
  const _MealLine(this.meal, this.items);
  final String meal;
  final String items;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 72,
              child: Text(meal, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
            ),
            Expanded(
              child: Text(
                items,
                style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
}

// 5. Profile, Mentor & Digital ID Card
class ProfileIdCardPage extends ConsumerWidget {
  const ProfileIdCardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(appControllerProvider).snapshot?.profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile & Digital ID')),
      body: p == null
          ? const EmptyHint(icon: Icons.badge_outlined, title: 'No profile', subtitle: 'Sync first.')
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Styled Digital ID Card with QR
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(color: CuPalette.brand.withValues(alpha: 0.45)),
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
                            style: TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.0),
                          ),
                          Spacer(),
                          Text('STUDENT ID', style: TextStyle(color: CuPalette.brandDark, fontSize: 11, fontWeight: FontWeight.w800)),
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
                                Text(p.name, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                                const SizedBox(height: 3),
                                Text(p.uid, style: const TextStyle(color: CuPalette.brandDark, fontSize: 14.5, fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Builder(builder: (_) {
                                  final cleanSem = p.semester.trim();
                                  final showSem = cleanSem.isNotEmpty && cleanSem != '0';
                                  final parts = [
                                    if (p.section.trim().isNotEmpty) p.section.trim(),
                                    if (showSem) 'Sem $cleanSem',
                                  ];
                                  return Text(
                                    parts.isEmpty ? '—' : parts.join(' • '),
                                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                                  );
                                }),
                                if (p.validUpto.isNotEmpty)
                                  Text('Valid upto ${p.validUpto}', style: const TextStyle(color: Colors.white54, fontSize: 11)),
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
                            child: QrImageView(data: p.uid, size: 64, padding: EdgeInsets.zero),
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
                        Text(p.mentorName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                        if (p.mentorCabin.isNotEmpty) Text(p.mentorCabin),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (p.mentorPhone.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => _openExternal(context, 'tel:${p.mentorPhone}'),
                                icon: const Icon(Icons.call_outlined, size: 16),
                                label: const Text('Call'),
                              ),
                            if (p.mentorEmail.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => _openExternal(context, 'mailto:${p.mentorEmail}'),
                                icon: const Icon(Icons.email_outlined, size: 16),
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
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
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
            child: Text(k, style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5))),
        ],
      ),
    );
  }
}

// 6. Unified Notices & Delta Alerts Inbox
class NoticesPage extends ConsumerWidget {
  const NoticesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final notices = state.snapshot?.notices ?? const [];
    final alerts = state.alerts;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notices & Updates'),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(appControllerProvider.notifier).markAllAlertsRead();
              for (final n in notices) {
                ref.read(appControllerProvider.notifier).markNoticeRead(n.id);
              }
            },
            child: const Text('Mark read'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionHeader(title: 'Updates', padding: EdgeInsets.fromLTRB(4, 4, 4, 10)),
          if (alerts.isEmpty)
            const SurfaceCard(child: Text('No new updates'))
          else
            ...alerts.map((a) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SurfaceCard(
                    padding: const EdgeInsets.all(14),
                    borderColor: a.isRead ? null : CuPalette.brand,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            StatusPill(label: a.category, color: a.isRead ? Colors.grey : CuPalette.brand),
                            const Spacer(),
                            Text(a.createdAtIso.split('T').first, style: const TextStyle(fontSize: 11)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(a.body, style: const TextStyle(fontSize: 12.5)),
                      ],
                    ),
                  ),
                )),
          const SectionHeader(title: 'CUIMS Notices & Library'),
          if (notices.isEmpty)
            const SurfaceCard(child: Text('No portal notices available.'))
          else
            ...notices.map((n) {
              final read = state.readNoticeIds.contains(n.id);
              final col = n.category == 'Important'
                  ? CuPalette.danger
                  : (n.category == 'Library' ? CuPalette.warning : CuPalette.info);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  borderColor: read ? null : col.withValues(alpha: 0.45),
                  onTap: () => ref.read(appControllerProvider.notifier).markNoticeRead(n.id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          StatusPill(label: n.category, color: col),
                          const Spacer(),
                          Text(n.date, style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(n.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(n.body, style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

// 7. Leaves Tracker + Safe Official CUIMS Links
class LeavesPage extends ConsumerWidget {
  const LeavesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final leaves = state.snapshot?.leaves ?? const [];
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Leaves Tracker'),
        actions: [
          TextButton.icon(
            onPressed: state.isSyncing
                ? null
                : () => ref.read(appControllerProvider.notifier).refreshDutyLeaves(),
            icon: const Icon(Icons.sync_rounded, size: 16),
            label: const Text('Duty Leave'),
          ),
        ],
      ),
      body: _LazySection(
        section: 'leaves',
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Apply on CUIMS', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonal(
                      onPressed: () => _openExternal(context, '${bundle.baseUrl}${bundle.endpoint("dutyLeave", "/frmStudentApplyDutyLeave.aspx")}'),
                      child: const Text('Duty Leave'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => _openExternal(context, '${bundle.baseUrl}${bundle.endpoint("hostelLeave", "/frmStudentHostelLeave.aspx")}'),
                      child: const Text('Hostel Leave'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SectionHeader(title: 'Application History'),
          if (leaves.isEmpty)
            const SurfaceCard(child: Text('No leave applications found.'))
          else
            ...leaves.map((l) {
              final col = l.status == 'Approved'
                  ? CuPalette.safe
                  : (l.status == 'Rejected' ? CuPalette.danger : CuPalette.warning);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.type, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('${l.fromDate} → ${l.toDate}', style: const TextStyle(fontSize: 12.5)),
                            Text(l.reason, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      StatusPill(label: l.status, color: col),
                    ],
                  ),
                ),
              );
            }),
        ],
        ),
      ),
    );
  }
}

// 8. MOOC Coordinators & SWC Portal
class MoocsSwcPage extends ConsumerWidget {
  const MoocsSwcPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final moocs = state.snapshot?.moocCoordinators ?? const [];
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();

    return Scaffold(
      appBar: AppBar(title: const Text('MOOCs & SWC')),
      body: _LazySection(
        section: 'moocs',
        child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.support_agent_rounded, color: CuPalette.info),
              title: const Text('Student Welfare Committee (SWC)', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Open official SWC request portal'),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: () => _openExternal(context, '${bundle.baseUrl}${bundle.endpoint("swcRequest", "/frmSWCRequest.aspx")}'),
            ),
          ),
          const SectionHeader(title: 'MOOC Coordinators'),
          ...moocs.map((m) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.coordinatorName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      Text('${m.department} • ${m.platform}', style: const TextStyle(fontSize: 12.5)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (m.email.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: () => _openExternal(context, 'mailto:${m.email}'),
                              icon: const Icon(Icons.email_outlined, size: 15),
                              label: const Text('Email'),
                            ),
                          if (m.phone.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: () => _openExternal(context, 'tel:${m.phone}'),
                              icon: const Icon(Icons.call_outlined, size: 15),
                              label: const Text('Call'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
        ],
        ),
      ),
    );
  }
}
