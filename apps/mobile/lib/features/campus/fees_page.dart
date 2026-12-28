import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import 'campus_shared.dart';

class FeesPage extends ConsumerWidget {
  const FeesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(appControllerProvider).snapshot;
    final fees = snap?.feeSummary;
    final fmt =
        NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    return Scaffold(
      appBar: AppBar(title: const Text('Fee Statements')),
      body: LazySection(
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
                            Expanded(
                              child: _FeeCol(
                                'Total Demand',
                                fmt.format(fees.totalDemand),
                                Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _FeeCol(
                                'Paid',
                                fmt.format(fees.totalPaid),
                                CuPalette.safe,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _FeeCol(
                                'Balance',
                                fmt.format(fees.balanceDue),
                                fees.balanceDue > 0
                                    ? CuPalette.danger
                                    : CuPalette.safe,
                              ),
                            ),
                          ],
                        ),
                        if (fees.dueDate.isNotEmpty) ...[
                          const Divider(height: 20),
                          Text(
                            fees.dueDate,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SectionHeader(title: 'Receipts & Online Payments'),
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
                                    Text(
                                      r.head,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      [
                                        if (r.date.isNotEmpty) r.date,
                                        if (r.mode.isNotEmpty) r.mode,
                                        if (r.receiptNo.isNotEmpty) r.receiptNo,
                                      ].join(' • '),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    r.amount > 0
                                        ? fmt.format(r.amount)
                                        : 'Official',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        PdfExportService.shareFeeReceipt(
                                      profile: snap.profile,
                                      receipt: r,
                                    ),
                                    icon: const Icon(
                                      Icons.picture_as_pdf_outlined,
                                      size: 15,
                                    ),
                                    label: const Text(
                                      'PDF',
                                      style: TextStyle(fontSize: 12),
                                    ),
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
            child: Text(
              val,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: color,
              ),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
}
