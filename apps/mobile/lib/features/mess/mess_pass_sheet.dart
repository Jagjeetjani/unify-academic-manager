import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../app/theme.dart';
import '../../core/services/screen_brightness_bridge.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/code128_barcode.dart';
import '../../core/widgets/shared_widgets.dart';
import 'mess_pass_helpers.dart';

/// Opens the iOS 26 Auto-Brightness Mess Pass modal sheet from the detached QR button.
Future<void> showMessPassSheet(BuildContext context) {
  HapticFeedback.selectionClick();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const MessPassSheet(),
  );
}

class MessPassSheet extends ConsumerStatefulWidget {
  const MessPassSheet({super.key});

  @override
  ConsumerState<MessPassSheet> createState() => _MessPassSheetState();
}

class _MessPassSheetState extends ConsumerState<MessPassSheet>
    with WidgetsBindingObserver {
  static const int _pollIntervalSeconds = 5;

  double? _previousBrightness;
  bool _brightnessBoostApplied = false;
  bool _isResumed = true;

  Timer? _pollTimer;
  MessBarcodeToken? _token;
  bool _loading = false;
  bool _sessionExpired = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final wantsBoost = ref.read(appControllerProvider).preferences.messMaxBrightness;
    if (wantsBoost) {
      _applyBrightnessBoost();
    }
    _fetchToken();
    _startPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _pollTimer = null;
    if (_brightnessBoostApplied) {
      unawaited(ScreenBrightnessBridge.restoreBrightness(_previousBrightness));
      _brightnessBoostApplied = false;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_isResumed) {
        _isResumed = true;
        final wantsBoost =
            ref.read(appControllerProvider).preferences.messMaxBrightness;
        if (wantsBoost && !_brightnessBoostApplied) {
          _applyBrightnessBoost();
        }
        _fetchToken();
        _startPolling();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _isResumed = false;
      _pollTimer?.cancel();
      _pollTimer = null;
      if (_brightnessBoostApplied) {
        unawaited(ScreenBrightnessBridge.restoreBrightness(_previousBrightness));
        _brightnessBoostApplied = false;
      }
    }
  }

  Future<void> _applyBrightnessBoost() async {
    final prev = await ScreenBrightnessBridge.setMaxBrightness();
    if (!mounted) {
      await ScreenBrightnessBridge.restoreBrightness(prev);
      return;
    }
    _previousBrightness ??= prev;
    _brightnessBoostApplied = true;
  }

  Future<void> _toggleMaxBrightness(bool next) async {
    HapticFeedback.selectionClick();
    final prefs = ref.read(appControllerProvider).preferences;
    await ref
        .read(appControllerProvider.notifier)
        .updatePreferences(prefs.copyWith(messMaxBrightness: next));
    if (next) {
      await _applyBrightnessBoost();
    } else if (_brightnessBoostApplied) {
      await ScreenBrightnessBridge.restoreBrightness(_previousBrightness);
      _brightnessBoostApplied = false;
    }
    if (mounted) setState(() {});
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(seconds: _pollIntervalSeconds),
      (_) {
        if (_isResumed && mounted && !_sessionExpired) {
          _fetchToken();
        }
      },
    );
  }

  Future<void> _fetchToken() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await ref.read(appControllerProvider.notifier).fetchMessBarcode();
    if (!mounted) return;
    if (res.isErr) {
      final f = res.failureOrNull!;
      final expired = f.code == PortalErrorCode.sessionExpired;
      setState(() {
        _loading = false;
        _sessionExpired = expired;
        _error = f.message;
        if (expired) {
          _token = null;
          _pollTimer?.cancel();
          _pollTimer = null;
        }
      });
      return;
    }
    setState(() {
      _loading = false;
      _sessionExpired = false;
      _error = null;
      _token = res.dataOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final prefs = state.preferences;
    final profile = state.snapshot?.profile;
    final hostel = state.snapshot?.hostel;
    final meal = resolveActiveMealWindow(
      DateTime.now(),
      use24Hour: prefs.use24HourTime,
    );
    final mode = prefs.messPassMode;
    final uid = profile?.uid.trim() ?? '';
    final payload = (_token?.code.trim().isNotEmpty == true)
        ? _token!.code.trim()
        : (uid.isNotEmpty ? uid : 'CU-DEMO-PASS');
    final displayId = uid.isNotEmpty ? uid : payload;
    final subtitle = (hostel != null && hostel.messName.trim().isNotEmpty)
        ? hostel.messName.trim()
        : 'Student Meal Pass';
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      decoration: BoxDecoration(
        color: CuPalette.cardBg(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(
          color: CuPalette.isDark(context)
              ? CuPalette.cardBorder(context)
              : Colors.transparent,
          width: 0.6,
        ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 38,
                height: 4.5,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: CuPalette.secondaryFill(context),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),

            // Header: Mess Pass + subtitle + circular X dismiss
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mess Pass',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: CuPalette.label(context),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh pass',
                  onPressed: _loading ? null : _fetchToken,
                  icon: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.refresh_rounded,
                          size: 20,
                          color: CuPalette.blue(context),
                        ),
                ),
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: CuPalette.secondaryFill(context),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Meal window pill + tappable Max Brightness pill
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: (meal.isActive
                            ? CuPalette.green(context)
                            : CuPalette.blue(context))
                        .withValues(alpha: CuPalette.isDark(context) ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6.5,
                        height: 6.5,
                        decoration: BoxDecoration(
                          color: meal.isActive
                              ? CuPalette.green(context)
                              : CuPalette.blue(context),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          meal.displayText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: meal.isActive
                                ? CuPalette.green(context)
                                : CuPalette.blue(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => _toggleMaxBrightness(!prefs.messMaxBrightness),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: (prefs.messMaxBrightness
                              ? CuPalette.orange(context)
                              : CuPalette.secondaryLabel(context))
                          .withValues(
                        alpha: CuPalette.isDark(context) ? 0.22 : 0.13,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.wb_sunny_rounded,
                          size: 13,
                          color: prefs.messMaxBrightness
                              ? CuPalette.orange(context)
                              : CuPalette.secondaryLabel(context),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Max Brightness',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: prefs.messMaxBrightness
                                ? CuPalette.orange(context)
                                : CuPalette.secondaryLabel(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // PURE WHITE high-contrast scanner plate (ALWAYS #FFFFFF in Light, Dark & AMOLED)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.black12, width: 0.8),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 16,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: _sessionExpired
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.lock_clock_outlined,
                          color: CuPalette.danger,
                          size: 38,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Session expired — Sign in to refresh live mess pass',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.black87,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            context.push('/login');
                          },
                          child: const Text('Sign in'),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (mode == 'both' || mode == 'qr') ...[
                          Center(
                            child: QrImageView(
                              data: payload,
                              size: mode == 'qr' ? 200 : 152,
                              padding: EdgeInsets.zero,
                              backgroundColor: Colors.white,
                              eyeStyle: const QrEyeStyle(
                                eyeShape: QrEyeShape.square,
                                color: Colors.black,
                              ),
                              dataModuleStyle: const QrDataModuleStyle(
                                dataModuleShape: QrDataModuleShape.square,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        ],
                        if (mode == 'both') ...[
                          const SizedBox(height: 16),
                          const Divider(height: 1, color: Color(0x1F000000)),
                          const SizedBox(height: 14),
                        ],
                        if (mode == 'both' || mode == 'barcode') ...[
                          if (_token != null && _token!.imageBytes.isNotEmpty)
                            Image.memory(
                              _token!.imageBytes,
                              height: mode == 'barcode' ? 110 : 68,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) => Code128Barcode(
                                data: payload,
                                height: mode == 'barcode' ? 96 : 58,
                              ),
                            )
                          else
                            Code128Barcode(
                              data: payload,
                              height: mode == 'barcode' ? 96 : 58,
                            ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          displayId,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (_token?.isDemo == true) ...[
                          const SizedBox(height: 3),
                          const Text(
                            'DEMO PASS · NOT FOR LIVE SCAN',
                            style: TextStyle(
                              color: Colors.black45,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ] else if (_error != null && _token == null) ...[
                          const SizedBox(height: 4),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: CuPalette.danger,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 14),

            // Mode switcher persisted to AppPreferences.messPassMode
            CuSegmentedControl<String>(
              segments: const [
                ('both', 'QR + Barcode'),
                ('qr', 'QR Only'),
                ('barcode', 'Barcode Only'),
              ],
              selected: mode,
              onChanged: (next) {
                HapticFeedback.selectionClick();
                ref
                    .read(appControllerProvider.notifier)
                    .updatePreferences(prefs.copyWith(messPassMode: next));
              },
            ),

            if (prefs.messMaxBrightness) ...[
              const SizedBox(height: 10),
              Text(
                'Screen brightness automatically restores when closed',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
