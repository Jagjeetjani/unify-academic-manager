import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../app/theme.dart';
import '../../core/services/screen_brightness_bridge.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_motion.dart';
import '../mess/blurred_shimmer_qr.dart';
import '../mess/mess_pass_helpers.dart';

/// Live rotating hostel mess meal barcode scanner screen.
/// Always renders on a pure-white high-contrast surface (even in Dark/AMOLED themes)
/// and pauses its 5-second polling timer whenever the app is not resumed.
/// Barcode tokens are strictly memory-only and never written to disk or logs.
class MessBarcodePage extends ConsumerStatefulWidget {
  const MessBarcodePage({super.key});

  @override
  ConsumerState<MessBarcodePage> createState() => _MessBarcodePageState();
}

class _MessBarcodePageState extends ConsumerState<MessBarcodePage>
    with WidgetsBindingObserver {
  static const int _pollIntervalSeconds = 5;

  Timer? _pollTimer;
  Timer? _tickTimer;
  MessBarcodeToken? _token;
  String? _error;
  bool _sessionExpired = false;
  bool _passwordChanged = false;
  bool _loading = false;
  bool _isResumed = true;
  double? _previousBrightness;
  bool _brightnessBoostApplied = false;
  int _secondsToRefresh = _pollIntervalSeconds;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final prefs = ref.read(appControllerProvider).preferences;
    if (prefs.isDayScholar) return;
    if (prefs.messMaxBrightness) {
      _applyBrightnessBoost();
    }
    _fetch();
    _startTimers();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTimers();
    if (_brightnessBoostApplied) {
      unawaited(ScreenBrightnessBridge.restoreBrightness(_previousBrightness));
      _brightnessBoostApplied = false;
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final prefs = ref.read(appControllerProvider).preferences;
    if (prefs.isDayScholar) return;
    if (state == AppLifecycleState.resumed) {
      if (!_isResumed) {
        _isResumed = true;
        if (prefs.messMaxBrightness && !_brightnessBoostApplied) {
          _applyBrightnessBoost();
        }
        _fetch();
        _startTimers();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _isResumed = false;
      _stopTimers();
      if (_brightnessBoostApplied) {
        unawaited(ScreenBrightnessBridge.restoreBrightness(_previousBrightness));
        _brightnessBoostApplied = false;
      }
    }
  }

  Future<void> _applyBrightnessBoost() async {
    final prev = await ScreenBrightnessBridge.setMaxBrightness();
    if (!mounted || !_isResumed) {
      await ScreenBrightnessBridge.restoreBrightness(prev);
      return;
    }
    _previousBrightness ??= prev;
    _brightnessBoostApplied = true;
  }

  void _startTimers() {
    _stopTimers();
    _secondsToRefresh = _pollIntervalSeconds;
    _pollTimer = Timer.periodic(
      const Duration(seconds: _pollIntervalSeconds),
      (_) {
        if (_isResumed && mounted && !_sessionExpired) {
          _fetch();
        }
      },
    );
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_isResumed || !mounted || _sessionExpired) return;
      setState(() {
        _secondsToRefresh =
            _secondsToRefresh <= 1 ? _pollIntervalSeconds : _secondsToRefresh - 1;
      });
    });
  }

  void _stopTimers() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  Future<void> _fetch() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await ref.read(appControllerProvider.notifier).fetchMessBarcode();
    if (!mounted) return;
    if (res.isErr) {
      final f = res.failureOrNull!;
      final pwdChanged = f.code == PortalErrorCode.invalidCredentials;
      final expired = f.code == PortalErrorCode.sessionExpired || pwdChanged;
      setState(() {
        _loading = false;
        _sessionExpired = expired;
        _passwordChanged = pwdChanged;
        _error = pwdChanged ? 'Password changed — Sign in again' : f.message;
        if (expired) {
          _token = null;
          _stopTimers();
        }
      });
      return;
    }
    setState(() {
      _loading = false;
      _sessionExpired = false;
      _passwordChanged = false;
      _error = null;
      _token = res.dataOrNull;
      _secondsToRefresh = _pollIntervalSeconds;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final meal = resolveActiveMealWindow(
      DateTime.now(),
      use24Hour: state.preferences.use24HourTime,
      messMenu: state.messMenu,
    );
    if (state.preferences.isDayScholar) {
      return Scaffold(
        appBar: AppBar(title: const Text('Mess Meal Code')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: CuGroupedCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.qr_code_2_rounded,
                    size: 40,
                    color: CuPalette.secondaryLabel(context),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Hostel residents only',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: CuPalette.label(context),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Hostel residents only — switch in Settings if you move to a hostel',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => context.push('/profile'),
                    icon: const Icon(Icons.badge_rounded, size: 18),
                    label: const Text('Open Digital ID'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final hostel = state.snapshot?.hostel;
    final token = _token;
    final progress = (_secondsToRefresh / _pollIntervalSeconds).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mess Meal Code'),
        actions: [
          CuAnimatedRefreshButton(
            tooltip: 'Refresh barcode',
            size: 20,
            isLoading: _loading,
            onPressed: _loading ? null : _fetch,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              StatusPill(
                label: meal.isActive
                    ? meal.mealName
                    : 'Next: ${meal.nextMealLabel}',
                color: CuPalette.warning,
                icon: Icons.restaurant_menu_rounded,
              ),
              const SizedBox(width: 8),
              if (token?.isDemo == true)
                const StatusPill(label: 'DEMO', color: CuPalette.info),
              const Spacer(),
              if (hostel != null && hostel.roomNo.isNotEmpty)
                Text(
                  hostel.roomNo,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),

          // Pure-white high-contrast scanner card (forced white even in Dark/AMOLED mode).
          // Zero duplicate "Mess Meal Code" title inside the card; dynamically sized QR
          // fills ~78-84% of the card width with generous white quiet zone for scanners.
          LayoutBuilder(
            builder: (_, constraints) {
              final qrSide =
                  (constraints.maxWidth * 0.82).clamp(200.0, 280.0);
              final hasValidToken = token != null &&
                  (token.imageBytes.isNotEmpty || token.code.trim().isNotEmpty);

              return Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.black12),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x14000000),
                      blurRadius: 16,
                      offset: Offset(0, 6),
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
                            size: 42,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _passwordChanged
                                ? 'Password changed — Sign in again'
                                : 'Session expired — Sign in to refresh barcode',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: () => context.push('/login'),
                            child: const Text('Sign in'),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Center(
                            child: AnimatedSwitcher(
                              duration: isReducedMotion(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 220),
                              child: !hasValidToken
                                  ? BlurredShimmerQrPlaceholder(
                                      key: const ValueKey('barcode-placeholder'),
                                      size: qrSide,
                                      isLoading: _loading,
                                      errorText: _error,
                                      onRetry: _fetch,
                                    )
                                  : SizedBox(
                                      key: ValueKey(
                                        'barcode-live-${token.code}-${token.imageBytes.length}',
                                      ),
                                      width: qrSide,
                                      height: qrSide,
                                      child: token.imageBytes.isNotEmpty
                                          ? Image.memory(
                                              token.imageBytes,
                                              width: qrSide,
                                              height: qrSide,
                                              fit: BoxFit.contain,
                                              gaplessPlayback: true,
                                              errorBuilder: (_, __, ___) =>
                                                  BlurredShimmerQrPlaceholder(
                                                size: qrSide,
                                                isLoading: false,
                                                errorText:
                                                    'Unable to decode image.',
                                                onRetry: _fetch,
                                              ),
                                            )
                                          : token.isDemo
                                              ? Center(
                                                  child: QrImageView(
                                                    data: token.code,
                                                    size: qrSide,
                                                    padding: EdgeInsets.zero,
                                                    backgroundColor:
                                                        Colors.white,
                                                    eyeStyle: const QrEyeStyle(
                                                      eyeShape:
                                                          QrEyeShape.square,
                                                      color: Colors.black,
                                                    ),
                                                    dataModuleStyle:
                                                        const QrDataModuleStyle(
                                                      dataModuleShape:
                                                          QrDataModuleShape
                                                              .square,
                                                      color: Colors.black,
                                                    ),
                                                  ),
                                                )
                                              : QrImageView(
                                                  data: token.code.trim(),
                                                  size: qrSide,
                                                  padding: EdgeInsets.zero,
                                                  backgroundColor: Colors.white,
                                                  eyeStyle: const QrEyeStyle(
                                                    eyeShape: QrEyeShape.square,
                                                    color: Colors.black,
                                                  ),
                                                  dataModuleStyle:
                                                      const QrDataModuleStyle(
                                                    dataModuleShape:
                                                        QrDataModuleShape
                                                            .square,
                                                    color: Colors.black,
                                                  ),
                                                ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            hasValidToken && token.isDemo
                                ? 'SAMPLE ONLY · ${token.code}'
                                : 'Hold steady under scanner',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
              );
            },
          ),

          const SizedBox(height: 18),
          if (!_sessionExpired) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: progress,
                backgroundColor: Theme.of(context).colorScheme.outlineVariant,
                color: _loading ? CuPalette.info : CuPalette.safe,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _loading
                        ? 'Refreshing...'
                        : 'Refreshes in ${_secondsToRefresh}s · Valid ${token?.validSeconds ?? 12}s',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: _loading ? null : _fetch,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Refresh'),
                ),
              ],
            ),
          ],
          if (hostel != null && hostel.messName.isNotEmpty) ...[
            const SizedBox(height: 16),
            SurfaceCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hostel.messName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (hostel.messTimings.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      hostel.messTimings,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
