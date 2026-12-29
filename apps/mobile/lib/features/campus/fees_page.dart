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

  bool _isPaymentCounterSummary(String text) {
    final lower = text.trim().toLowerCase();
    return lower.contains('paid') && lower.contains('failed online');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(appControllerProvider).snapshot;
    final fees = snap?.feeSummary;
    final receipts = filterDownloadableReceipts(fees);
    final hasPendingDues = fees != null && fees.balanceDue > 0;
    final showDueDate = fees != null &&
        fees.dueDate.trim().isNotEmpty &&
        !_isPaymentCounterSummary(fees.dueDate);
    final fmt =
        NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
    final bottomPad = 24 + MediaQuery.paddingOf(context).bottom;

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
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
                children: [
                  if (hasPendingDues) ...[
                    CuGroupedCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      borderColor: CuPalette.red(context).withValues(
                        alpha: CuPalette.isDark(context) ? 0.55 : 0.35,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: CuPalette.red(context).withValues(
                                alpha: CuPalette.isDark(context) ? 0.22 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Icon(
                              Icons.account_balance_wallet_rounded,
                              size: 20,
                              color: CuPalette.red(context),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pending Dues',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: CuPalette.red(context),
                                  ),
                                ),
                                const SizedBox(height: 1.5),
                                Text(
                                  fmt.format(fees.balanceDue),
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: CuPalette.label(context),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (showDueDate) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    fees.dueDate.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: CuPalette.secondaryLabel(context),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  const CuSectionHeader(
                    title: 'RECEIPTS',
                    padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
                  ),
                  if (receipts.isEmpty)
                    CuGroupedCard(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No downloadable receipts yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    )
                  else
                    for (final r in receipts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: CuGroupedCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.head,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: CuType.rowTitle.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: CuPalette.label(context),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if (r.date.isNotEmpty) r.date,
                                        if (r.mode.isNotEmpty) r.mode,
                                        if (r.receiptNo.isNotEmpty) r.receiptNo,
                                      ].join(' · '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            CuPalette.secondaryLabel(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    if (r.amount > 0) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        fmt.format(r.amount),
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: CuPalette.green(context),
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Material(
                                color: CuPalette.blue(context).withValues(
                                  alpha:
                                      CuPalette.isDark(context) ? 0.22 : 0.12,
                                ),
                                borderRadius: BorderRadius.circular(999),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () =>
                                      PdfExportService.shareFeeReceipt(
                                    profile: snap.profile,
                                    receipt: r,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.picture_as_pdf_outlined,
                                          size: 15,
                                          color: CuPalette.blue(context),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          'PDF',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
                                            color: CuPalette.blue(context),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
      ),
    );
  }
}
