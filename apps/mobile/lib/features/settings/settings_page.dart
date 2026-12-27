import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_db/local_db.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/state/app_controller.dart';
import '../../core/widgets/shared_widgets.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<bool> _confirmAction(
    BuildContext context, {
    required String title,
    required String body,
    required String confirmLabel,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: CuPalette.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  Future<void> _exportBackup(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final pass = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Backup Passphrase'),
        content: TextField(controller: ctrl, obscureText: true, decoration: const InputDecoration(labelText: 'Min 6 chars')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Export')),
        ],
      ),
    );
    ctrl.dispose();
    if (pass == null || pass.trim().length < 6) return;
    final env = await ref.read(appControllerProvider.notifier).exportEncryptedBackup(pass.trim());
    await Share.share(env, subject: 'CU_Pulse_Backup.cuabak');
  }

  Future<void> _editBundle(BuildContext context, WidgetRef ref, String current) async {
    final ctrl = TextEditingController(text: current);
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Config URL'),
        content: TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'https://.../cuims_bundle.json')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Update')),
        ],
      ),
    );
    ctrl.dispose();
    if (url == null || url.isEmpty) return;
    await ref.read(appControllerProvider.notifier).refreshRemoteBundle(url);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final prefs = state.preferences;
    final ctrl = ref.read(appControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Theme'),
                  trailing: DropdownButton<AppThemeChoice>(
                    value: prefs.themeChoice,
                    underline: const SizedBox(),
                    items: const [
                      DropdownMenuItem(value: AppThemeChoice.system, child: Text('System')),
                      DropdownMenuItem(value: AppThemeChoice.light, child: Text('Light')),
                      DropdownMenuItem(value: AppThemeChoice.dark, child: Text('Dark')),
                      DropdownMenuItem(value: AppThemeChoice.amoled, child: Text('AMOLED')),
                    ],
                    onChanged: (v) {
                      if (v != null) ctrl.updatePreferences(prefs.copyWith(themeChoice: v));
                    },
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.fingerprint_rounded),
                  title: const Text('App Lock'),
                  value: prefs.biometricLockEnabled,
                  onChanged: (v) async {
                    if (v) {
                      final supported = await LocalAuthentication().isDeviceSupported();
                      if (!supported && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Set up a phone PIN or biometric lock in device settings first.'),
                          ),
                        );
                        return;
                      }
                    }
                    await ctrl.updatePreferences(prefs.copyWith(biometricLockEnabled: v));
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: const Text('Hide CGPA'),
                  value: prefs.hideCgpa,
                  onChanged: (v) => ctrl.updatePreferences(prefs.copyWith(hideCgpa: v)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.alarm_outlined),
                  title: const Text('Class Reminders'),
                  value: prefs.classRemindersEnabled,
                  onChanged: (v) => ctrl.updatePreferences(prefs.copyWith(classRemindersEnabled: v)),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.flag_outlined),
                  title: Text('Target ${prefs.targetAttendance.toInt()}%'),
                  subtitle: Slider(
                    value: prefs.targetAttendance.clamp(60, 95),
                    min: 60,
                    max: 95,
                    divisions: 7,
                    onChanged: (v) => ctrl.updatePreferences(prefs.copyWith(targetAttendance: v)),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('Auto-sync'),
                  trailing: DropdownButton<int>(
                    value: prefs.backgroundSyncHours,
                    underline: const SizedBox(),
                    items: const [
                      DropdownMenuItem(value: 0, child: Text('Off')),
                      DropdownMenuItem(value: 3, child: Text('3h')),
                      DropdownMenuItem(value: 6, child: Text('6h')),
                      DropdownMenuItem(value: 12, child: Text('12h')),
                    ],
                    onChanged: (v) {
                      if (v != null) ctrl.updatePreferences(prefs.copyWith(backgroundSyncHours: v));
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.enhanced_encryption_outlined),
                  title: const Text('Export Backup'),
                  onTap: () => _exportBackup(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cloud_download_outlined),
                  title: Text('Bundle v${state.bundle?.bundleVersion ?? 1}'),
                  onTap: () => _editBundle(context, ref, prefs.remoteBundleUrl),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.logout_rounded, color: CuPalette.danger),
                  title: const Text('Sign out', style: TextStyle(color: CuPalette.danger)),
                  onTap: () async {
                    final ok = await _confirmAction(
                      context,
                      title: 'Sign out?',
                      body: 'Clears cached academic snapshots and alerts from this device.',
                      confirmLabel: 'Sign out',
                    );
                    if (!ok) return;
                    await ctrl.signOut(wipeLocalData: false);
                    if (context.mounted) context.go('/onboarding');
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.delete_forever_outlined, color: CuPalette.danger),
                  title: const Text('Reset Data', style: TextStyle(color: CuPalette.danger)),
                  onTap: () async {
                    final ok = await _confirmAction(
                      context,
                      title: 'Reset all data?',
                      body: 'Deletes all cached snapshots, alerts, tasks, and settings.',
                      confirmLabel: 'Reset',
                    );
                    if (!ok) return;
                    await ctrl.signOut(wipeLocalData: true);
                    if (context.mounted) context.go('/onboarding');
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
