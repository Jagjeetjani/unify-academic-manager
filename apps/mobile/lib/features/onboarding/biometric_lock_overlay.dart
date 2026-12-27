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

  @override
  void initState() {
    super.initState();
    Future.microtask(_unlock);
  }

  Future<void> _unlock() async {
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) {
        ref.read(appControllerProvider.notifier).setUnlocked(true);
        return;
      }
      final ok = await _auth.authenticate(
        localizedReason: 'Unlock CU Pulse to view your academic records',
        options: const AuthenticationOptions(biometricOnly: false, stickyAuth: true),
      );
      if (ok) {
        ref.read(appControllerProvider.notifier).setUnlocked(true);
      } else {
        setState(() => _error = 'Authentication cancelled.');
      }
    } catch (e) {
      setState(() => _error = 'Unable to authenticate: $e');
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
                const SizedBox(height: 8),
                Text(
                  _error.isEmpty ? 'Verify your identity to continue.' : _error,
                  style: TextStyle(
                    color: _error.isEmpty
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : CuPalette.danger,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: _unlock,
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Unlock'),
                ),
              ],
            ),
          ),
        ),
      );
}
