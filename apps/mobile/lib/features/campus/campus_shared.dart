import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/state/app_controller.dart';

/// True only for paid/official downloadable receipts (excludes failed/pending online attempts).
bool isDownloadableFeeReceipt(FeeReceipt receipt) {
  final status = receipt.status.trim().toLowerCase();
  if (status.contains('fail') ||
      status.contains('pending') ||
      status.contains('cancel') ||
      status.contains('abort') ||
      status.contains('reject') ||
      status.contains('error')) {
    return false;
  }
  return true;
}

/// Filters [fees] down to official/paid downloadable receipts only.
List<FeeReceipt> filterDownloadableReceipts(FeeSummary? fees) {
  if (fees == null) return const [];
  return fees.receipts.where(isDownloadableFeeReceipt).toList();
}

/// Opens only safe external schemes (`https`, `tel`, `mailto`).
Future<void> openCampusExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'tel' && uri.scheme != 'mailto')) {
    return;
  }
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Triggers an automatic one-shot on-demand section fetch on first visit when
/// cached data is empty, and wraps content in pull-to-refresh.
class LazySection extends ConsumerStatefulWidget {
  const LazySection({
    super.key,
    required this.section,
    required this.child,
  });

  final String section;
  final Widget child;

  @override
  ConsumerState<LazySection> createState() => _LazySectionState();
}

class _LazySectionState extends ConsumerState<LazySection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref
            .read(appControllerProvider.notifier)
            .ensureSectionLoaded(widget.section);
      }
    });
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: () => ref
            .read(appControllerProvider.notifier)
            .refreshSectionNow(widget.section),
        child: widget.child,
      );
}
