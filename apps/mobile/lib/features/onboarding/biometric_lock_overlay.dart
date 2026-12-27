import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';

class BiometricLockOverlay extends ConsumerStatefulWidget {
  const BiometricLockOverlay({super.key});

  @override
  ConsumerState<BiometricLockOverlay> createState() => _BiometricLockOverlayState();
}

class _BiometricLockOverlayState extends ConsumerState<BiometricLockOverlay> {
  final LocalAuthentication _auth = LocalAuthentication();
  String _error = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_unlock);
  }

  Future<void> _unlock() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) {
        // Device genuinely has no screen lock / biometric hardware configured.
        if (mounted) {
          ref.read(appControllerProvider.notifier).setUnlocked(true);
        }
        return;
      }
      final ok = await _auth.authenticate(
        localizedReason: 'Unlock CU Pulse',
        options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
      if (!mounted) return;
      if (ok) {
        ref.read(appControllerProvider.notifier).setUnlocked(true);
      } else {
        setState(() => _error = 'Authentication cancelled. Tap Unlock to retry.');
      }
    } catch (e) {
      // Never silently unlock on unexpected auth errors.
      if (!mounted) return;
      setState(() => _error = 'Lock verification failed. Tap Unlock to retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: CuPalette.brand.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.fingerprint_rounded, size: 52, color: CuPalette.brand),
                ),
                const SizedBox(height: 18),
                Text(
                  'CU Pulse Locked',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                if (_error.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error,
                    style: const TextStyle(color: CuPalette.danger, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: _busy ? null : _unlock,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.lock_open_rounded),
                  label: Text(_busy ? 'Verifying...' : 'Unlock'),
                ),
              ],
            ),
          ),
        ),
      );
}
