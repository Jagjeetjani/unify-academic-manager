import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _uidCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscure = true;
  String? _captchaCollectStatus;

  @override
  void initState() {
    super.initState();
    _uidCtrl.text = ref.read(appControllerProvider).savedUid;
    _uidCtrl.addListener(_onUidChanged);
  }

  void _onUidChanged() {
    if (kDebugMode && mounted) setState(() {});
  }

  @override
  void dispose() {
    _uidCtrl.removeListener(_onUidChanged);
    _uidCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _collectCaptchas() async {
    final uid = _uidCtrl.text.trim();
    if (uid.length < 4) return;
    setState(() => _captchaCollectStatus = 'Collecting 0/20...');
    final res = await ref
        .read(appControllerProvider.notifier)
        .collectCaptchaSamplesDebug(
          uid: uid,
          count: 20,
          onProgress: (done, total) {
            if (mounted) {
              setState(() => _captchaCollectStatus = 'Collecting $done/$total...');
            }
          },
        );
    if (!mounted) return;
    setState(() {
      _captchaCollectStatus = res.isOk
          ? 'Saved ${res.dataOrNull} samples in cuims_debug_capture/captcha_samples/'
          : res.failureOrNull?.message;
    });
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final state = ref.read(appControllerProvider);
    final ocrAllowed = state.preferences.autoSolveCaptcha &&
        (state.bundle?.ocrEnabled ?? true);
    final res = await ref.read(appControllerProvider.notifier).signInCuims(
          uid: _uidCtrl.text.trim(),
          password: _passCtrl.text,
          captchaSolver: HybridCaptchaSolver(context, ocrEnabled: ocrAllowed),
        );
    if (!mounted) return;
    if (res.isOk) {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('CUIMS')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                TextFormField(
                  controller: _uidCtrl,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'UID',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().length < 4) ? 'Required' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _passCtrl,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    ),
                  ),
                  validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      'Capture Debug Diagnostics',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                      'DEBUG ONLY • saves HTML & CAPTCHA (never passwords)',
                      style: TextStyle(fontSize: 11),
                    ),
                    value: state.debugCaptureEnabled,
                    onChanged: (v) => ref
                        .read(appControllerProvider.notifier)
                        .setDebugCaptureEnabled(v),
                  ),
                  if (_uidCtrl.text.trim().length >= 4) ...[
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      onPressed: state.isSyncing ? null : _collectCaptchas,
                      icon: const Icon(Icons.collections_outlined, size: 17),
                      label: const Text('Collect 20 CAPTCHA Samples'),
                    ),
                    if (_captchaCollectStatus != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _captchaCollectStatus!,
                        style: const TextStyle(fontSize: 11.5),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ],
                if (state.errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    state.errorMessage!,
                    style: const TextStyle(color: CuPalette.danger, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: state.isSyncing ? null : _submit,
                    child: state.isSyncing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Sign in',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                  ),
                ),
                if (state.isSyncing && state.syncStage.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    state.syncStage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextButton(
                  onPressed: state.isSyncing
                      ? null
                      : () async {
                          await ref.read(appControllerProvider.notifier).startDemoMode();
                          if (context.mounted) context.go('/home');
                        },
                  child: const Text('Demo Mode'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
