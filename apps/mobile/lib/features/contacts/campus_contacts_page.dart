import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'campus_contacts_models.dart';

class CampusContactsPage extends ConsumerStatefulWidget {
  const CampusContactsPage({super.key});

  @override
  ConsumerState<CampusContactsPage> createState() => _CampusContactsPageState();
}

class _CampusContactsPageState extends ConsumerState<CampusContactsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  String _selectedCategory = 'all';
  bool _refreshing = false;
  bool _ivrExpanded = false;
  bool _desksExpanded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(appControllerProvider).campusContacts == null) {
        ref.read(appControllerProvider.notifier).refreshCampusContacts();
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    HapticFeedback.selectionClick();
    setState(() => _refreshing = true);
    await ref
        .read(appControllerProvider.notifier)
        .refreshCampusContacts(forceRefresh: true);
    if (mounted) setState(() => _refreshing = false);
  }

  Future<void> _launchPhone(String number) async {
    HapticFeedback.lightImpact();
    final uri = Uri(scheme: 'tel', path: number.trim());
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      _copyText(number, label: 'Phone number');
    }
  }

  Future<void> _launchEmail(String email, StudentProfile? profile) async {
    HapticFeedback.selectionClick();
    final uri = buildInstitutionalMailtoUri(email: email, profile: profile);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      _copyText(email, label: 'Email');
    }
  }

  void _copyText(String value, {String label = 'Copied'}) {
    HapticFeedback.selectionClick();
    Clipboard.setData(ClipboardData(text: value.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied: ${value.trim()}')),
    );
  }

  Future<void> _handleCallTap(CampusContact contact) async {
    if (contact.phones.isEmpty) return;
    if (contact.phones.length == 1) {
      await _launchPhone(contact.phones.first);
      return;
    }
    await _showNumberPicker(contact);
  }

  Future<void> _handleEmailTap(
    CampusContact contact,
    StudentProfile? profile,
  ) async {
    if (contact.emails.isEmpty) return;
    if (contact.emails.length == 1) {
      await _launchEmail(contact.emails.first, profile);
      return;
    }
    await _showEmailPicker(contact, profile);
  }

  Future<void> _handleCopyTap(CampusContact contact) async {
    final items = <(String, String)>[
      for (final p in contact.phones) ('Phone', p),
      for (final e in contact.emails) ('Email', e),
    ];
    if (items.isEmpty) return;
    if (items.length == 1) {
      _copyText(items.first.$2, label: items.first.$1);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PickerSheet(
        title: 'Copy contact detail',
        rows: [
          for (final (kind, val) in items)
            ListTile(
              leading: Icon(
                kind == 'Phone' ? Icons.call_rounded : Icons.mail_rounded,
                color: CuPalette.blue(ctx),
              ),
              title: Text(
                kind == 'Phone' ? formatCampusPhone(val) : val,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(kind),
              trailing: const Icon(Icons.copy_rounded, size: 18),
              onTap: () {
                Navigator.of(ctx).pop();
                _copyText(val, label: kind);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _showNumberPicker(CampusContact contact) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PickerSheet(
        title: contact.title,
        rows: [
          for (final p in contact.phones)
            ListTile(
              leading: Icon(Icons.call_rounded, color: CuPalette.green(ctx)),
              title: Text(
                formatCampusPhone(p),
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              trailing: IconButton(
                tooltip: 'Copy number',
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _copyText(p, label: 'Phone number');
                },
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _launchPhone(p);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _showEmailPicker(
    CampusContact contact,
    StudentProfile? profile,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PickerSheet(
        title: contact.title,
        rows: [
          for (final e in contact.emails)
            ListTile(
              leading: Icon(Icons.mail_rounded, color: CuPalette.blue(ctx)),
              title: Text(
                e,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              trailing: IconButton(
                tooltip: 'Copy email',
                icon: const Icon(Icons.copy_rounded, size: 18),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _copyText(e, label: 'Email');
                },
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _launchEmail(e, profile);
              },
            ),
        ],
      ),
    );
  }

  IconData _sosIcon(String id) => switch (id) {
        'medical_emergency' => Icons.local_hospital_rounded,
        'fire_emergency' => Icons.local_fire_department_rounded,
        'campus_security' => Icons.shield_rounded,
        'women_cell' => Icons.security_rounded,
        'anti_ragging' => Icons.gpp_good_rounded,
        _ => Icons.emergency_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final dir = state.campusContacts;
    final profile = state.snapshot?.profile;
    final isDark = CuPalette.isDark(context);
    final bottomPad = 28 + MediaQuery.paddingOf(context).bottom;
    final allContacts = dir?.contacts ?? const <CampusContact>[];
    final sosContacts = dir?.emergencyContacts ?? const <CampusContact>[];
    final filtered = filterCampusContacts(
      contacts: allContacts,
      query: _query,
      category: _selectedCategory,
    );

    final grouped = <String, List<CampusContact>>{};
    for (final c in filtered) {
      grouped.putIfAbsent(c.category, () => []).add(c);
    }
    final orderedGroups = CampusContactCategory.orderedKeys
        .where((k) => grouped.containsKey(k))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Campus Contacts'),
        actions: [
          CuAnimatedRefreshButton(
            tooltip: 'Refresh directory',
            size: 20,
            isLoading: _refreshing,
            onPressed: _refreshing ? null : _refresh,
          ),
        ],
      ),
      body: dir == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 10, 16, bottomPad),
              children: [
                // Pinned 24x7 SOS / Emergency Strip
                if (sosContacts.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CuPalette.red(context).withValues(
                        alpha: isDark ? 0.16 : 0.08,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: CuPalette.red(context).withValues(
                          alpha: isDark ? 0.45 : 0.28,
                        ),
                        width: 0.8,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.emergency_rounded,
                              size: 16,
                              color: CuPalette.red(context),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '24×7 EMERGENCY SOS',
                              style: CuType.kicker.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: CuPalette.red(context),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final c in sosContacts)
                              Material(
                                color: CuPalette.cardBg(context),
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => _handleCallTap(c),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: CuPalette.red(context)
                                            .withValues(alpha: 0.28),
                                        width: 0.6,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _sosIcon(c.id),
                                          size: 15,
                                          color: CuPalette.red(context),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          c.sosLabel,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: CuPalette.label(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Search bar
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search ambulance, bus, refund, CULMS, B1…',
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          ),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),

                // Category filter chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final (key, label) in [
                        ('all', 'All'),
                        for (final k in CampusContactCategory.orderedKeys)
                          (k, CampusContactCategory.chipLabel(k)),
                      ]) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(label),
                            selected: _selectedCategory == key,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedCategory = key);
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                if (filtered.isEmpty)
                  CuGroupedCard(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'No contacts match "$_query".',
                        style: TextStyle(
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ),
                  )
                else
                  for (final cat in orderedGroups) ...[
                    CuSectionHeader(
                      title: CampusContactCategory.label(cat),
                      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                    ),
                    for (final c in grouped[cat]!)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ContactCard(
                          contact: c,
                          onCall: c.phones.isEmpty
                              ? null
                              : () => _handleCallTap(c),
                          onEmail: c.emails.isEmpty
                              ? null
                              : () => _handleEmailTap(c, profile),
                          onCopy: (c.phones.isEmpty && c.emails.isEmpty)
                              ? null
                              : () => _handleCopyTap(c),
                        ),
                      ),
                  ],

                // Collapsible IVR Guide
                if (dir.helplineIvr.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  CuGroupedCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _ivrExpanded = !_ivrExpanded);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.dialpad_rounded,
                                  size: 18,
                                  color: CuPalette.blue(context),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '1800-257-1800 IVR Guide',
                                    style: CuType.rowTitle.copyWith(
                                      fontSize: 14.5,
                                      color: CuPalette.label(context),
                                    ),
                                  ),
                                ),
                                Icon(
                                  _ivrExpanded
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  color: CuPalette.secondaryLabel(context),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_ivrExpanded) ...[
                          Divider(
                            height: 0.6,
                            color: CuPalette.separator(context),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(14),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final opt in dir.helplineIvr)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: CuPalette.secondaryFill(context),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${opt.digit} · ${opt.label}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: CuPalette.label(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // Collapsible Block Info Desks
                if (dir.infoDesks.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  CuGroupedCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _desksExpanded = !_desksExpanded);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.location_city_rounded,
                                  size: 18,
                                  color: CuPalette.indigoColor(context),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Block Info Desks',
                                    style: CuType.rowTitle.copyWith(
                                      fontSize: 14.5,
                                      color: CuPalette.label(context),
                                    ),
                                  ),
                                ),
                                Icon(
                                  _desksExpanded
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  color: CuPalette.secondaryLabel(context),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_desksExpanded) ...[
                          Divider(
                            height: 0.6,
                            color: CuPalette.separator(context),
                          ),
                          for (var i = 0; i < dir.infoDesks.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 0.6,
                                indent: 14,
                                color: CuPalette.separator(context),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 92,
                                    child: Text(
                                      dir.infoDesks[i].desk,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: CuPalette.label(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      dir.infoDesks[i].coverage,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color:
                                            CuPalette.secondaryLabel(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 18),
                Text(
                  formatContactsVerifiedLabel(dir.lastVerified),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: CuPalette.tertiaryLabel(context),
                  ),
                ),
              ],
            ),
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.contact,
    this.onCall,
    this.onEmail,
    this.onCopy,
  });

  final CampusContact contact;
  final VoidCallback? onCall;
  final VoidCallback? onEmail;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final secondary = CuPalette.secondaryLabel(context);
    final accent = contact.isEmergency
        ? CuPalette.red(context)
        : CuPalette.blue(context);

    return CuGroupedCard(
      padding: const EdgeInsets.all(14),
      borderColor: contact.isEmergency
          ? CuPalette.red(context).withValues(alpha: isDark ? 0.40 : 0.25)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  contact.title,
                  style: CuType.rowTitle.copyWith(
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(context),
                  ),
                ),
              ),
              if (contact.hours == '24×7') ...[
                const SizedBox(width: 8),
                StatusPill(label: contact.hours, color: accent),
              ],
            ],
          ),
          if (contact.hours.isNotEmpty && contact.hours != '24×7') ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(Icons.schedule_rounded, size: 13, color: secondary),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    contact.hours,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.8,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (contact.notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              contact.notes,
              style: TextStyle(fontSize: 12.2, color: secondary, height: 1.3),
            ),
          ],
          if (contact.location.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: CuPalette.secondaryFill(context),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_on_outlined, size: 13, color: secondary),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      contact.location,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: secondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onCall != null)
                _ActionPill(
                  icon: Icons.call_rounded,
                  label: contact.phones.length > 1
                      ? 'Call (${contact.phones.length})'
                      : 'Call',
                  color: contact.isEmergency
                      ? CuPalette.red(context)
                      : CuPalette.green(context),
                  onTap: onCall!,
                ),
              if (onEmail != null)
                _ActionPill(
                  icon: Icons.mail_rounded,
                  label: contact.emails.length > 1
                      ? 'Email (${contact.emails.length})'
                      : 'Email',
                  color: CuPalette.blue(context),
                  onTap: onEmail!,
                ),
              if (onCopy != null)
                _ActionPill(
                  icon: Icons.copy_rounded,
                  label: 'Copy',
                  color: secondary,
                  onTap: onCopy!,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: color.withValues(alpha: CuPalette.isDark(context) ? 0.20 : 0.11),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _PickerSheet extends StatelessWidget {
  const _PickerSheet({required this.title, required this.rows});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          0,
          12,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Material(
          color: CuPalette.cardBg(context),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: CuPalette.cardBorder(context), width: 0.6),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 8),
                    decoration: BoxDecoration(
                      color: CuPalette.secondaryFill(context),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: CuPalette.label(context),
                    ),
                  ),
                ),
                Divider(height: 0.6, color: CuPalette.separator(context)),
                ...rows,
              ],
            ),
          ),
        ),
      );
}
