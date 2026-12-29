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
import '../../core/widgets/unify_motion.dart';
import 'blurred_shimmer_qr.dart';
import 'mess_menu_models.dart';
import 'mess_pass_helpers.dart';
import 'weekly_mess_menu_sheet.dart';

/// Opens the pure, auto-brightness iOS 26 Mess QR modal sheet.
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
  bool _revealUid = false;

  Timer? _pollTimer;
  Timer? _clockTimer;
  MessBarcodeToken? _token;
  bool _loading = false;
  bool _sessionExpired = false;
  bool _passwordChanged = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final prefs = ref.read(appControllerProvider).preferences;
    if (prefs.isDayScholar) return;
    if (prefs.messMaxBrightness) {
      _applyBrightnessBoost();
    }
    _fetchToken();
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
    if (ref.read(appControllerProvider).preferences.isDayScholar) return;
    if (state == AppLifecycleState.resumed) {
      if (!_isResumed) {
        _isResumed = true;
        final wantsBoost =
            ref.read(appControllerProvider).preferences.messMaxBrightness;
        if (wantsBoost && !_brightnessBoostApplied) {
          _applyBrightnessBoost();
        }
        _fetchToken();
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

  void _startTimers() {
    _stopTimers();
    _pollTimer = Timer.periodic(
      const Duration(seconds: _pollIntervalSeconds),
      (_) {
        if (_isResumed && mounted && !_sessionExpired) {
          _fetchToken();
        }
      },
    );
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _stopTimers() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _clockTimer?.cancel();
    _clockTimer = null;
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
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final prefs = state.preferences;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final isDark = CuPalette.isDark(context);

    if (prefs.isDayScholar) {
      return Container(
        decoration: BoxDecoration(
          color: CuPalette.cardBg(context),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(
            color: isDark ? CuPalette.cardBorder(context) : Colors.transparent,
            width: 0.6,
          ),
        ),
        padding: EdgeInsets.fromLTRB(20, 10, 20, 24 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4.5,
                margin: const EdgeInsets.only(bottom: 18),
                decoration: BoxDecoration(
                  color: CuPalette.secondaryFill(context),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Center(
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: CuPalette.secondaryFill(context),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.qr_code_2_rounded,
                  size: 28,
                  color: CuPalette.secondaryLabel(context),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Hostel residents only',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: CuPalette.label(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Hostel residents only — switch in Settings if you move to a hostel',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.35,
                color: CuPalette.secondaryLabel(context),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: CuPalette.blue(context),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: () {
                Navigator.of(context).pop();
                context.push('/profile');
              },
              icon: const Icon(Icons.badge_rounded, size: 19),
              label: const Text(
                'Open Digital ID',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                context.push('/settings');
              },
              child: const Text('Change stay mode in Settings'),
            ),
          ],
        ),
      );
    }

    final profile = state.snapshot?.profile;
    final hostel = state.snapshot?.hostel;
    final now = DateTime.now();
    final meal = resolveActiveMealWindow(
      now,
      use24Hour: prefs.use24HourTime,
      messMenu: state.messMenu,
    );
    final menuDate =
        meal.isTomorrow ? now.add(const Duration(days: 1)) : now;
    final menuItem = resolveMealItem(
      state.messMenu,
      menuDate,
      meal.mealName,
    );
    final uid = profile?.uid.trim() ?? '';
    final hasValidToken = _token != null &&
        (_token!.code.trim().isNotEmpty || _token!.imageBytes.isNotEmpty);
    final payload = hasValidToken ? _token!.code.trim() : '';
    final rawUid = uid;
    final masked = prefs.hideCgpa && !_revealUid;
    final displayUid = rawUid.isEmpty
        ? ''
        : (masked
            ? (rawUid.length > 4
                ? '••••${rawUid.substring(rawUid.length - 4)}'
                : '••••••')
            : rawUid);
    final subtitle = (hostel != null && hostel.messName.trim().isNotEmpty)
        ? hostel.messName.trim()
        : 'Hostel Meal Pass';
    final mealPillText = meal.isActive
        ? '${meal.mealName} · ${meal.remainingLabel}'
        : (meal.isTomorrow
            ? 'Tomorrow · ${meal.nextMealLabel} ${meal.nextMealTime}'
            : 'Next · ${meal.nextMealLabel} ${meal.nextMealTime}');
    final mealColor =
        meal.isActive ? CuPalette.green(context) : CuPalette.blue(context);
    final tokenStatusText = hasValidToken
        ? 'Live token · refreshes every 5s'
        : (_loading ? 'Fetching live pass…' : 'Waiting for live pass');
    final tokenDotColor = hasValidToken ? CuPalette.safe : CuPalette.warning;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      decoration: BoxDecoration(
        color: CuPalette.cardBg(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(
          color: isDark ? CuPalette.cardBorder(context) : Colors.transparent,
          width: 0.6,
        ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 10, 18, 20 + bottomInset),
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

            // Header: Mess QR + Hostel/Mess subtitle + circular X dismiss
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mess QR',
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
                  tooltip: 'Refresh Mess QR',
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
                    color: mealColor.withValues(alpha: isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6.5,
                        height: 6.5,
                        decoration: BoxDecoration(
                          color: mealColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          mealPillText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: mealColor,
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
                          .withValues(alpha: isDark ? 0.22 : 0.13),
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

            // Single PURE-WHITE high-contrast QR plate (ALWAYS #FFFFFF in Light, Dark & AMOLED)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.black12, width: 0.8),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 18,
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
                          size: 40,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _passwordChanged
                              ? 'Password changed — Sign in again'
                              : 'Session expired — Sign in to refresh live Mess QR',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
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
                        Center(
                          child: AnimatedSwitcher(
                            duration: isReducedMotion(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            child: !hasValidToken
                                ? BlurredShimmerQrPlaceholder(
                                    key: const ValueKey('sheet-qr-placeholder'),
                                    size: 212,
                                    isLoading: _loading,
                                    errorText: _error,
                                    onRetry: _fetchToken,
                                  )
                                : (_token!.code.trim().isEmpty &&
                                        _token!.imageBytes.isNotEmpty)
                                    ? Image.memory(
                                        _token!.imageBytes,
                                        key: ValueKey(
                                          'sheet-img-${_token!.imageBytes.length}',
                                        ),
                                        height: 212,
                                        width: 212,
                                        fit: BoxFit.contain,
                                        gaplessPlayback: true,
                                      )
                                    : QrImageView(
                                        key: ValueKey('sheet-qr-$payload'),
                                        data: payload,
                                        size: 212,
                                        padding: EdgeInsets.zero,
                                        backgroundColor: Colors.white,
                                        eyeStyle: const QrEyeStyle(
                                          eyeShape: QrEyeShape.square,
                                          color: Colors.black,
                                        ),
                                        dataModuleStyle:
                                            const QrDataModuleStyle(
                                          dataModuleShape:
                                              QrDataModuleShape.square,
                                          color: Colors.black,
                                        ),
                                      ),
                          ),
                        ),
                        if (displayUid.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          GestureDetector(
                            onTap: () {
                              if (!prefs.hideCgpa) return;
                              HapticFeedback.selectionClick();
                              setState(() => _revealUid = !_revealUid);
                            },
                            child: Text(
                              displayUid,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.black,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.1,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ] else
                          const SizedBox(height: 14),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CuPulsingDot(
                              color: tokenDotColor,
                              size: 6,
                              active: hasValidToken,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: AnimatedSwitcher(
                                duration: isReducedMotion(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                child: Text(
                                  tokenStatusText,
                                  key: ValueKey(tokenStatusText),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.black54,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),

            if (menuItem != null && menuItem.isNotEmpty) ...[
              const SizedBox(height: 12),
              Material(
                color: (isDark ? Colors.white : Colors.black)
                    .withValues(alpha: isDark ? 0.06 : 0.04),
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => showWeeklyMessMenuSheet(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                meal.isActive
                                    ? 'ON THE MENU · ${meal.mealName.toUpperCase()}'
                                    : (meal.isTomorrow
                                        ? 'TOMORROW · ${meal.nextMealLabel.toUpperCase()}'
                                        : 'NEXT ON MENU · ${meal.nextMealLabel.toUpperCase()}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.45,
                                  color: CuPalette.orange(context),
                                ),
                              ),
                              const SizedBox(height: 4),
                              MessMenuDishLines(
                                item: menuItem,
                                unifiedMaxLines: 2,
                                fontSize: 12.5,
                                textColor: CuPalette.label(context),
                                preferredStayMode: prefs.stayMode,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Week',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: CuPalette.blue(context),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: CuPalette.blue(context),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],

            if (prefs.messMaxBrightness) ...[
              const SizedBox(height: 12),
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
