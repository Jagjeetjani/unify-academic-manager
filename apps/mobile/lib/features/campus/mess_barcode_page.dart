import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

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
  bool _loading = false;
  bool _isResumed = true;
  int _secondsToRefresh = _pollIntervalSeconds;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (ref.read(appControllerProvider).preferences.isDayScholar) return;
    _fetch();
    _startTimers();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTimers();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (ref.read(appControllerProvider).preferences.isDayScholar) return;
    if (state == AppLifecycleState.resumed) {
      if (!_isResumed) {
        _isResumed = true;
        _fetch();
        _startTimers();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _isResumed = false;
      _stopTimers();
    }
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
      final expired = f.code == PortalErrorCode.sessionExpired;
      setState(() {
        _loading = false;
        _sessionExpired = expired;
        _error = f.message;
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
      _error = null;
      _token = res.dataOrNull;
      _secondsToRefresh = _pollIntervalSeconds;
    });
  }

  String _currentMealLabel() {
    final mins = DateTime.now().hour * 60 + DateTime.now().minute;
    if (mins < 570) return 'Breakfast';
    if (mins < 870) return 'Lunch';
    if (mins < 1095) return 'Snacks';
    return 'Dinner';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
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
                label: _currentMealLabel(),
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
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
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
                      const Text(
                        'Session expired — Sign in to refresh barcode',
                        textAlign: TextAlign.center,
                        style: TextStyle(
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
                : token == null
                    ? SizedBox(
                        height: 140,
                        child: Center(
                          child: _error != null
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.error_outline, color: CuPalette.danger, size: 32),
                                    const SizedBox(height: 8),
                                    Text(
                                      _error!,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: Colors.black87, fontSize: 13),
                                    ),
                                  ],
                                )
                              : const CircularProgressIndicator(color: CuPalette.brand),
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (token.imageBytes.isNotEmpty)
                            Image.memory(
                              token.imageBytes,
                              height: 120,
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) => const Padding(
                                padding: EdgeInsets.all(20),
                                child: Text(
                                  'Unable to decode barcode image.',
                                  style: TextStyle(color: CuPalette.danger),
                                ),
                              ),
                            )
                          else
                            SizedBox(
                              height: 108,
                              width: double.infinity,
                              child: CustomPaint(
                                painter: _DemoBarcodePainter(seed: token.code),
                              ),
                            ),
                          const SizedBox(height: 14),
                          Text(
                            token.isDemo ? 'SAMPLE ONLY · ${token.code}' : 'Hold steady under scanner',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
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
                Text(
                  _loading
                      ? 'Refreshing...'
                      : 'Refreshes in ${_secondsToRefresh}s · Valid ${token?.validSeconds ?? 12}s',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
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

class _DemoBarcodePainter extends CustomPainter {
  _DemoBarcodePainter({required this.seed});
  final String seed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    var x = 8.0;
    var h = 2166136261;
    for (final c in seed.codeUnits) {
      h ^= c;
      h = (h * 16777619) & 0x7fffffff;
    }
    var i = 0;
    while (x < size.width - 8) {
      final bit = ((h >> (i % 24)) + i * 7) & 3;
      final barW = (bit == 0) ? 2.0 : (bit == 1 ? 3.5 : (bit == 2 ? 5.0 : 1.5));
      if (i.isEven || i < 4 || x > size.width - 20) {
        canvas.drawRect(Rect.fromLTWH(x, 6, barW, size.height - 12), paint);
      }
      x += barW + ((i % 3 == 0) ? 2.5 : 1.8);
      i++;
    }
  }

  @override
  bool shouldRepaint(covariant _DemoBarcodePainter oldDelegate) =>
      oldDelegate.seed != seed;
}
