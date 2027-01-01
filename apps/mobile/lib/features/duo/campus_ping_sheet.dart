import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/theme.dart';
import '../../core/services/duo_engine.dart';
import '../../core/state/app_controller.dart';

Future<void> showCampusPingSheet(
  BuildContext context, {
  required String partnerName,
  DateTime? nowOverride,
}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CampusPingSheet(
        partnerName: partnerName,
        nowOverride: nowOverride,
      ),
    );

/// Minimalist 1-tap Campus Ping bottom sheet (`useRootNavigator: true`).
/// Auto-dismisses 450ms after sending with a crisp checkmark and honors a
/// 30-second outgoing cooldown without spamming Firestore.
class CampusPingSheet extends ConsumerStatefulWidget {
  const CampusPingSheet({
    super.key,
    required this.partnerName,
    this.nowOverride,
  });

  final String partnerName;
  final DateTime? nowOverride;

  @override
  ConsumerState<CampusPingSheet> createState() => _CampusPingSheetState();
}

class _CampusPingSheetState extends ConsumerState<CampusPingSheet> {
  DuoPingType? _sentType;
  bool _sending = false;
  Timer? _cooldownTimer;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _dismissTimer?.cancel();
    super.dispose();
  }

  Future<void> _send(DuoPingType type) async {
    if (_sending || _sentType != null) return;
    setState(() => _sending = true);
    final ok =
        await ref.read(appControllerProvider.notifier).sendDuoPing(type);
    if (!mounted) return;
    if (ok) {
      HapticFeedback.mediumImpact();
      setState(() {
        _sending = false;
        _sentType = type;
      });
      _dismissTimer = Timer(const Duration(milliseconds: 450), () {
        if (mounted) Navigator.of(context).pop();
      });
    } else {
      setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final theme = Theme.of(context);
    final isDark = CuPalette.isDark(context);
    final bg = theme.cardTheme.color ??
        (isDark ? CuPalette.darkCard : CuPalette.lightCard);
    final primary = theme.colorScheme.primary;
    final green = CuPalette.green(context);
    final now = widget.nowOverride ?? DateTime.now();
    final cooldown = DuoPing.remainingCooldownSeconds(
      lastSentAt: state.duoState.lastPingSentAt,
      now: now,
    );
    final bottomPad = MediaQuery.viewInsetsOf(context).bottom > 0
        ? MediaQuery.viewInsetsOf(context).bottom + 12.0
        : MediaQuery.viewPaddingOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: theme.dividerColor, width: 0.6)),
      ),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 24 + bottomPad),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: CuPalette.tertiaryLabel(context),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quick Ping',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: CuPalette.label(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Sent instantly to ${widget.partnerName}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (cooldown > 0 && _sentType == null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: CuPalette.secondaryFill(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Wait ${cooldown}s',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: CuPalette.secondaryLabel(context),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < DuoPingType.values.length; i++) ...[
              _PingPresetTile(
                type: DuoPingType.values[i],
                isSent: _sentType == DuoPingType.values[i],
                disabled: _sending || cooldown > 0 || _sentType != null,
                accent: _sentType == DuoPingType.values[i] ? green : primary,
                onTap: () => _send(DuoPingType.values[i]),
              ),
              if (i < DuoPingType.values.length - 1) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _PingPresetTile extends StatelessWidget {
  const _PingPresetTile({
    required this.type,
    required this.isSent,
    required this.disabled,
    required this.accent,
    required this.onTap,
  });

  final DuoPingType type;
  final bool isSent;
  final bool disabled;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final fill = isSent
        ? accent.withValues(alpha: isDark ? 0.22 : 0.12)
        : CuPalette.secondaryFill(context)
            .withValues(alpha: disabled ? 0.45 : (isDark ? 0.85 : 0.65));

    return Material(
      color: fill,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: disabled ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Text(type.emoji, style: const TextStyle(fontSize: 18)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  type.label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: disabled && !isSent
                        ? CuPalette.tertiaryLabel(context)
                        : CuPalette.label(context),
                  ),
                ),
              ),
              if (isSent)
                Icon(Icons.check_circle_rounded, color: accent, size: 20)
              else
                Icon(
                  Icons.arrow_upward_rounded,
                  size: 16,
                  color: disabled
                      ? CuPalette.tertiaryLabel(context)
                      : CuPalette.secondaryLabel(context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
