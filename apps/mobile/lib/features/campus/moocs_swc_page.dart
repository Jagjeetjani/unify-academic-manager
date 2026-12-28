import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'campus_shared.dart';

class MoocsSwcPage extends ConsumerStatefulWidget {
  const MoocsSwcPage({super.key});

  @override
  ConsumerState<MoocsSwcPage> createState() => _MoocsSwcPageState();
}

class _MoocsSwcPageState extends ConsumerState<MoocsSwcPage> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final allMoocs = state.snapshot?.moocCoordinators ?? const [];
    final q = _query.trim().toLowerCase();
    final moocs = q.isEmpty
        ? allMoocs
        : allMoocs.where((m) {
            return m.coordinatorName.toLowerCase().contains(q) ||
                m.department.toLowerCase().contains(q) ||
                m.platform.toLowerCase().contains(q) ||
                m.email.toLowerCase().contains(q);
          }).toList();
    final bundle = state.bundle ?? PortalBundle.cuimsDefault();

    return Scaffold(
      appBar: AppBar(title: const Text('MOOCs & SWC')),
      body: LazySection(
        section: 'moocs',
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SurfaceCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.support_agent_rounded,
                  color: CuPalette.info,
                ),
                title: const Text(
                  'Student Welfare Committee (SWC)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text('Open official SWC request portal'),
                trailing: const Icon(Icons.open_in_new_rounded),
                onTap: () => openCampusExternal(
                  context,
                  '${bundle.baseUrl}${bundle.endpoint("swcRequest", "/frmSWCRequest.aspx")}',
                ),
              ),
            ),
            SectionHeader(
              title: 'MOOC Coordinators',
              trailing: Text(
                q.isEmpty ? '${allMoocs.length}' : '${moocs.length}/${allMoocs.length}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            if (allMoocs.isNotEmpty) ...[
              TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Search institute, program, name or block',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (moocs.isEmpty)
              SurfaceCard(
                child: Text(
                  allMoocs.isEmpty
                      ? 'Pull to refresh to load MOOC coordinators.'
                      : 'No coordinators match "$_query".',
                ),
              )
            else
              ...moocs.map((m) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SurfaceCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.coordinatorName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            '${m.department} • ${m.platform}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (m.email.isNotEmpty)
                                OutlinedButton.icon(
                                  onPressed: () => openCampusExternal(
                                    context,
                                    'mailto:${m.email}',
                                  ),
                                  icon: const Icon(
                                    Icons.email_outlined,
                                    size: 15,
                                  ),
                                  label: const Text('Email'),
                                ),
                              if (m.phone.isNotEmpty)
                                OutlinedButton.icon(
                                  onPressed: () => openCampusExternal(
                                    context,
                                    'tel:${m.phone}',
                                  ),
                                  icon: const Icon(
                                    Icons.call_outlined,
                                    size: 15,
                                  ),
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
