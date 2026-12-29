import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';
import '../../core/widgets/unify_logo.dart';
import '../../core/widgets/unify_motion.dart';
import '../dashboard/home_entrance.dart';
import 'first_login_sync_view.dart';

/// Minimal Apple iOS 26 direct login screen for **Unify**.
/// Supports live CUIMS auth, auto-OCR CAPTCHA with smooth inline manual fallback,
/// Demo Mode, `.cuabak` restore, and `kDebugMode`-only diagnostics sheet.
class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _uidCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _captchaCtrl = TextEditingController();
  final _passFocus = FocusNode();
  final _captchaFocus = FocusNode();

  bool _obscure = true;
  bool _isCuimsSigningIn = false;
  String? _localError;
  String? _captchaCollectStatus;

  // Inline manual CAPTCHA state (hidden unless OCR requests manual verification).
  CaptchaChallenge? _pendingCaptcha;
  String? _captchaHint;
  Completer<String?>? _captchaCompleter;

  @override
  void initState() {
    super.initState();
    _uidCtrl.text = ref.read(appControllerProvider).savedUid;
  }

  @override
  void dispose() {
    _cancelPendingCaptcha();
    _uidCtrl.dispose();
    _passCtrl.dispose();
    _captchaCtrl.dispose();
    _passFocus.dispose();
    _captchaFocus.dispose();
    super.dispose();
  }

  void _cancelPendingCaptcha() {
    if (_captchaCompleter != null && !_captchaCompleter!.isCompleted) {
      _captchaCompleter!.complete(null);
    }
    _captchaCompleter = null;
    _pendingCaptcha = null;
    _captchaHint = null;
  }

  Future<String?> _requestInlineCaptcha(
    CaptchaChallenge challenge, {
    String initialText = '',
    String? hint,
  }) {
    _cancelPendingCaptcha();
    final completer = Completer<String?>();
    setState(() {
      _pendingCaptcha = challenge;
      _captchaHint = hint;
      _captchaCtrl.text = initialText;
      _captchaCompleter = completer;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _captchaFocus.requestFocus();
    });
    return completer.future;
  }

  void _submitInlineCaptcha() {
    final text = _captchaCtrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.selectionClick();
    final completer = _captchaCompleter;
    setState(() {
      _pendingCaptcha = null;
      _captchaHint = null;
      _captchaCompleter = null;
    });
    if (completer != null && !completer.isCompleted) {
      completer.complete(text);
    }
  }

  Future<void> _reloadInlineCaptcha() async {
    final pending = _pendingCaptcha;
    if (pending?.onReload == null) return;
    HapticFeedback.selectionClick();
    final fresh = await pending!.onReload!();
    if (!mounted || fresh == null || fresh.isEmpty) return;
    setState(() {
      _pendingCaptcha = CaptchaChallenge(
        imageBytes: fresh,
        attempt: pending.attempt,
        onReload: pending.onReload,
      );
      _captchaCtrl.clear();
    });
  }

  Future<void> _submit() async {
    if (_captchaCompleter != null && !_captchaCompleter!.isCompleted) {
      _submitInlineCaptcha();
      return;
    }

    final uid = _uidCtrl.text.trim();
    final password = _passCtrl.text;
    if (uid.length < 4) {
      setState(() => _localError = 'Enter your University ID.');
      return;
    }
    if (password.isEmpty) {
      setState(() => _localError = 'Enter your password.');
      return;
    }
    setState(() {
      _localError = null;
      _isCuimsSigningIn = true;
    });
    FocusScope.of(context).unfocus();

    final state = ref.read(appControllerProvider);
    final ocrAllowed = state.preferences.autoSolveCaptcha &&
        (state.bundle?.ocrEnabled ?? true);

    try {
      final res = await ref.read(appControllerProvider.notifier).signInCuims(
            uid: uid,
            password: password,
            captchaSolver: _InlineHybridCaptchaSolver(
              ocrEnabled: ocrAllowed,
              onManualRequired: (ch, guess, hint) => _requestInlineCaptcha(
                ch,
                initialText: guess,
                hint: hint,
              ),
            ),
          );
      _cancelPendingCaptcha();
      if (!mounted) return;
      if (res.isOk) {
        ref.read(homeEntranceSeqProvider.notifier).state++;
        context.go('/home');
      }
    } finally {
      if (mounted) {
        setState(() => _isCuimsSigningIn = false);
      }
    }
  }

  Future<void> _restoreBackup() async {
    HapticFeedback.selectionClick();
    final res = await showDialog<({String envelope, String passphrase})>(
      context: context,
      builder: (_) => const _LoginRestoreBackupDialog(),
    );
    if (res == null || !mounted) return;
    try {
      await ref
          .read(appControllerProvider.notifier)
          .importEncryptedBackup(res.envelope, res.passphrase);
      if (mounted) context.go('/home');
    } catch (_) {
      if (mounted) {
        setState(
          () => _localError = 'Could not restore backup. Check passphrase or content.',
        );
      }
    }
  }

  Future<void> _openDebugSheet() async {
    if (!kDebugMode) return;
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer(
        builder: (_, modalRef, __) {
          final st = modalRef.watch(appControllerProvider);
          final uid = _uidCtrl.text.trim();
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Material(
              color: CuPalette.cardBg(ctx),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: CuPalette.cardBorder(ctx),
                  width: 0.6,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: CuPalette.secondaryFill(ctx),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Text(
                  'Developer Diagnostics',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(ctx),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Capture Debug Diagnostics',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'DEBUG ONLY · saves HTML & CAPTCHA (never passwords)',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: st.debugCaptureEnabled,
                  onChanged: (v) => modalRef
                      .read(appControllerProvider.notifier)
                      .setDebugCaptureEnabled(v),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: st.isSyncing || uid.length < 4
                      ? null
                      : () async {
                          Navigator.pop(ctx);
                          setState(
                            () => _captchaCollectStatus = 'Collecting 0/20...',
                          );
                          final res = await ref
                              .read(appControllerProvider.notifier)
                              .collectCaptchaSamplesDebug(
                                uid: uid,
                                count: 20,
                                onProgress: (done, total) {
                                  if (mounted) {
                                    setState(
                                      () => _captchaCollectStatus =
                                          'Collecting $done/$total...',
                                    );
                                  }
                                },
                              );
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.isOk
                                    ? 'Saved ${res.dataOrNull} CAPTCHA samples.'
                                    : (res.failureOrNull?.message ?? 'Failed.'),
                              ),
                            ),
                          );
                          setState(() => _captchaCollectStatus = null);
                        },
                  icon: const Icon(Icons.collections_outlined, size: 17),
                  label: Text(
                    uid.length < 4
                        ? 'Enter University ID to Collect 20 Samples'
                        : 'Collect 20 CAPTCHA Samples',
                  ),
                ),
              ],
            ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _friendlyStatus(String stage) {
    final s = stage.trim();
    if (s.isEmpty) return 'Connecting to CUIMS…';
    return s;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final isDark = CuPalette.isDark(context);
    final blue = CuPalette.blue(context);
    final errorText = _localError ?? state.errorMessage;
    final showCaptcha = _pendingCaptcha != null;
    final busy = state.isSyncing && !showCaptcha;
    final showSetupView =
        (state.isFirstLoginSync || _isCuimsSigningIn) && !showCaptcha;
    final reduced = isReducedMotion(context);

    return Scaffold(
      backgroundColor: isDark ? CuPalette.darkCanvas : CuPalette.lightCanvas,
      body: SafeArea(
        child: AnimatedSwitcher(
          duration:
              reduced ? Duration.zero : const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          child: showSetupView
              ? FirstLoginSyncView(
                  key: const ValueKey('first_login_setup'),
                  stage: state.syncStage,
                  progress: state.syncProgress,
                  phase1Complete: state.firstLoginDataReady,
                  preferences: state.preferences,
                  onUpdatePreferences: (next) => ref
                      .read(appControllerProvider.notifier)
                      .updatePreferences(next),
                  onCompleteSetup: () => ref
                      .read(appControllerProvider.notifier)
                      .completeFirstLoginSetup(),
                )
              : LayoutBuilder(
          key: const ValueKey('login_form'),
          builder: (_, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 26).clamp(0.0, double.infinity),
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Clean transparent top bar (kDebugMode-only diagnostics button)
                    SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          const Spacer(),
                          if (kDebugMode)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Developer diagnostics',
                              onPressed: _openDebugSheet,
                              icon: Icon(
                                Icons.bug_report_outlined,
                                size: 20,
                                color: CuPalette.secondaryLabel(context),
                              ),
                            ),
                        ],
                      ),
                    ),

                    const Spacer(flex: 2),

                    // Brand Header (Compact, Centered)
                    Center(
                      child: UnifyLogoMark(
                        size: 72,
                        showSquircle: true,
                        isBusy: busy,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Unify',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: CuPalette.label(context),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Unified Campus Hub',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Single Inset-Grouped Credential Card
                    CuGroupedCard(
                      padding: EdgeInsets.zero,
                      radius: 16,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.badge_outlined,
                                  size: 20,
                                  color: CuPalette.tertiaryLabel(context),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: _uidCtrl,
                                    textCapitalization:
                                        TextCapitalization.characters,
                                    textInputAction: TextInputAction.next,
                                    autocorrect: false,
                                    onSubmitted: (_) => _passFocus.requestFocus(),
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w500,
                                      color: CuPalette.label(context),
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'University ID',
                                      hintStyle: TextStyle(
                                        color: CuPalette.tertiaryLabel(context),
                                        fontWeight: FontWeight.w400,
                                      ),
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        vertical: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(
                            height: 0.5,
                            thickness: 0.5,
                            indent: 46,
                            color: CuPalette.separator(context),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.lock_outline_rounded,
                                  size: 20,
                                  color: CuPalette.tertiaryLabel(context),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: _passCtrl,
                                    focusNode: _passFocus,
                                    obscureText: _obscure,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) => _submit(),
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w500,
                                      color: CuPalette.label(context),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Password',
                                      hintStyle: TextStyle(
                                        color: CuPalette.tertiaryLabel(context),
                                        fontWeight: FontWeight.w400,
                                      ),
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        vertical: 13,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip:
                                      _obscure ? 'Show password' : 'Hide password',
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 19,
                                    color: CuPalette.tertiaryLabel(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Conditional Inline Manual CAPTCHA (hidden by default)
                    AnimatedSize(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      child: !showCaptcha
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: CuGroupedCard(
                                padding: const EdgeInsets.all(12),
                                radius: 16,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (_captchaHint != null) ...[
                                      Text(
                                        _captchaHint!,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color:
                                              CuPalette.secondaryLabel(context),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                    Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          child: Container(
                                            color: Colors.white,
                                            height: 40,
                                            child: Image.memory(
                                              _pendingCaptcha!.imageBytes,
                                              height: 40,
                                              fit: BoxFit.contain,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          tooltip: 'Reload CAPTCHA',
                                          onPressed: _reloadInlineCaptcha,
                                          icon: Icon(
                                            Icons.refresh_rounded,
                                            color: blue,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: _captchaCtrl,
                                      focusNode: _captchaFocus,
                                      textInputAction: TextInputAction.done,
                                      autocorrect: false,
                                      onSubmitted: (_) =>
                                          _submitInlineCaptcha(),
                                      decoration: const InputDecoration(
                                        hintText: 'Enter CAPTCHA code',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                    ),

                    if (_captchaCollectStatus != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _captchaCollectStatus!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                    ],

                    // Inline error pill right above Sign In
                    if (errorText != null && errorText.trim().isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: CuPalette.red(context)
                              .withValues(alpha: isDark ? 0.20 : 0.10),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          errorText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: CuPalette.red(context),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),

                    // Full-width Apple System Blue Sign In button
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: blue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        onPressed: busy ? null : _submit,
                        child: busy
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      _friendlyStatus(state.syncStage),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                showCaptcha ? 'Verify & Sign In' : 'Sign In',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),

                    const Spacer(flex: 3),

                    // Quiet bottom footer: Demo Mode · Restore .cuabak
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: blue,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: busy
                              ? null
                              : () async {
                                  await ref
                                      .read(appControllerProvider.notifier)
                                      .startDemoMode();
                                  if (context.mounted) context.go('/home');
                                },
                          child: const Text(
                            'Demo Mode',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '·',
                          style: TextStyle(
                            color: CuPalette.tertiaryLabel(context),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: blue,
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: busy ? null : _restoreBackup,
                          child: const Text(
                            'Restore .cuabak',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Independent student-built tool · On-device only',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}

class _InlineHybridCaptchaSolver implements CaptchaSolver {
  _InlineHybridCaptchaSolver({
    required this.ocrEnabled,
    required this.onManualRequired,
  });

  final bool ocrEnabled;
  final Future<String?> Function(
    CaptchaChallenge challenge,
    String guess,
    String? hint,
  ) onManualRequired;
  static const double _autoSubmitThreshold =
      CuimsCaptchaOcr.defaultAutoSubmitThreshold;
  static const int _maxSilentAttempts = 3;

  @override
  Future<String?> solve(CaptchaChallenge challenge) async {
    var guess = '';
    String? hint;

    if (ocrEnabled) {
      final result = CuimsCaptchaOcr.solve(challenge.imageBytes);
      if (!result.isEmpty) {
        guess = result.text;
        final pct = (result.confidence * 100).round();
        if (result.confidence >= _autoSubmitThreshold &&
            result.text.length >= 4 &&
            challenge.attempt <= _maxSilentAttempts) {
          return result.text;
        }
        hint = challenge.attempt > _maxSilentAttempts
            ? 'Auto-OCR paused — verify code ($pct% match)'
            : 'Pre-filled offline guess ($pct% match) — please verify';
      }
    }

    return onManualRequired(challenge, guess, hint);
  }
}

class _LoginRestoreBackupDialog extends StatefulWidget {
  const _LoginRestoreBackupDialog();

  @override
  State<_LoginRestoreBackupDialog> createState() =>
      _LoginRestoreBackupDialogState();
}

class _LoginRestoreBackupDialogState extends State<_LoginRestoreBackupDialog> {
  final _payloadCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _payloadCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final env = _payloadCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    if (env.isEmpty) {
      setState(() => _error = 'Paste your .cuabak backup content.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Passphrase must be at least 6 characters.');
      return;
    }
    Navigator.pop(context, (envelope: env, passphrase: pass));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Restore .cuabak'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _payloadCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: '.cuabak content',
                  hintText: 'Paste exported backup JSON envelope',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Passphrase',
                  hintText: 'Min 6 characters',
                  errorText: _error,
                ),
                onSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _submit, child: const Text('Restore')),
        ],
      );
}
