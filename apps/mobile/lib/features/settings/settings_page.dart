import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/theme.dart';
import '../../core/services/notification_service.dart';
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
    final pass = await showDialog<String>(
      context: context,
      builder: (_) => const _PassphraseDialog(
        title: 'Export Encrypted Backup',
        confirmLabel: 'Export',
      ),
    );
    if (pass == null) return;
    try {
      final env = await ref
          .read(appControllerProvider.notifier)
          .exportEncryptedBackup(pass);
      final dir = await getTemporaryDirectory();
      final ts = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final file = File(p.join(dir.path, 'CU_Pulse_Backup_$ts.cuabak'));
      await file.writeAsString(env);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/octet-stream')],
        subject: 'CU Pulse Encrypted Backup (.cuabak)',
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Encrypted backup exported.')),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  Future<void> _restoreBackup(BuildContext context, WidgetRef ref) async {
    final res = await showDialog<({String envelope, String passphrase})>(
      context: context,
      builder: (_) => const _RestoreBackupDialog(),
    );
    if (res == null) return;
    try {
      await ref
          .read(appControllerProvider.notifier)
          .importEncryptedBackup(res.envelope, res.passphrase);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Backup restored successfully.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not restore backup. Check passphrase or file content.'),
          ),
        );
      }
    }
  }

  Future<void> _editBundle(BuildContext context, WidgetRef ref, String current) async {
    final url = await showDialog<String>(
      context: context,
      builder: (_) => _BundleUrlDialog(initialUrl: current),
    );
    if (url == null) return;
    final res = await ref.read(appControllerProvider.notifier).refreshRemoteBundle(url);
    if (!context.mounted) return;
    if (res.usedFallback) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.error ?? 'Failed to load remote bundle.')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Updated to bundle v${res.bundle.bundleVersion}.')),
      );
    }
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
                  secondary: const Icon(Icons.auto_fix_high_outlined),
                  title: const Text('Auto-solve CAPTCHA (Offline OCR)'),
                  value: prefs.autoSolveCaptcha,
                  onChanged: (v) =>
                      ctrl.updatePreferences(prefs.copyWith(autoSolveCaptcha: v)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.schedule_rounded),
                  title: const Text('24-Hour Time'),
                  subtitle: const Text('Use 13:40 instead of 1:40 PM'),
                  value: prefs.use24HourTime,
                  onChanged: (v) =>
                      ctrl.updatePreferences(prefs.copyWith(use24HourTime: v)),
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
                  onChanged: (v) async {
                    if (v) {
                      final granted =
                          await NotificationService.instance.requestPermission();
                      if (!granted && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Enable notifications in Android Settings to receive class reminders.'),
                          ),
                        );
                      }
                    }
                    await ctrl.updatePreferences(
                      prefs.copyWith(classRemindersEnabled: v),
                    );
                  },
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
                  leading: const Icon(Icons.sync_lock_outlined),
                  title: const Text('Sync All Tabs'),
                  subtitle: const Text('Gentle 4.2s page pacing for full offline cache'),
                  onTap: state.isSyncing
                      ? null
                      : () async {
                          final res = await ctrl.refreshFullAllTabs(bypassCooldown: true);
                          if (!context.mounted) return;
                          final warns = res.dataOrNull?.syncWarnings.length ?? 0;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                res.isOk
                                    ? 'All tabs synced${warns > 0 ? " ($warns warning(s))" : ""}.'
                                    : (res.failureOrNull?.message ?? 'Sync failed.'),
                              ),
                            ),
                          );
                        },
                ),
                if (kDebugMode) ...[
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.bug_report_outlined),
                    title: const Text('Capture Debug Diagnostics'),
                    subtitle: const Text('DEBUG ONLY • no passwords stored'),
                    value: state.debugCaptureEnabled,
                    onChanged: ctrl.setDebugCaptureEnabled,
                  ),
                  const Divider(height: 1),
                  Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.troubleshoot_outlined),
                        title: const Text('Run All-Tabs Verification Probe'),
                        subtitle: Text(
                          state.isProbeRunning
                              ? (state.syncStage.isNotEmpty
                                  ? state.syncStage
                                  : 'Running verification probe...')
                              : 'DEBUG ONLY • 12-tab sliding-window capture',
                        ),
                        trailing: state.isProbeRunning
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.2),
                              )
                            : const Icon(Icons.play_arrow_rounded),
                        onTap: state.isProbeRunning
                            ? null
                            : () async {
                                final messenger = ScaffoldMessenger.of(context);
                                if (state.isDemoMode || !state.hasSession) {
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Sign in to CUIMS first to run the All-Tabs Verification Probe.',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                if (state.isSyncing) {
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Another sync is active — wait a moment and tap again.',
                                      ),
                                    ),
                                  );
                                  return;
                                }
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text('Starting All-Tabs Verification Probe...'),
                                  ),
                                );
                                final res = await ctrl.runAllTabsProbe();
                                if (!context.mounted) return;
                                messenger.hideCurrentSnackBar();
                                if (res.isOk) {
                                  final data = res.dataOrNull!;
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Probe finished: ${data.capturedCount}/${data.totalCount} sections captured — ready to pull',
                                      ),
                                    ),
                                  );
                                } else {
                                  messenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        res.failureOrNull?.message ?? 'Probe failed.',
                                      ),
                                    ),
                                  );
                                }
                              },
                      ),
                      if (state.isProbeRunning)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            value: state.syncProgress > 0 && state.syncProgress < 1
                                ? state.syncProgress
                                : null,
                          ),
                        ),
                    ],
                  ),
                ],
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.enhanced_encryption_outlined),
                  title: const Text('Export Backup (.cuabak)'),
                  onTap: () => _exportBackup(context, ref),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.restore_rounded),
                  title: const Text('Restore Backup'),
                  onTap: () => _restoreBackup(context, ref),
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
          const SizedBox(height: 16),
          Text(
            'Independent student-built tool. Not affiliated with Chandigarh University.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.title, required this.confirmLabel});
  final String title;
  final String confirmLabel;

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final val = _ctrl.text.trim();
    if (val.length < 6) {
      setState(() => _error = 'Enter at least 6 characters.');
      return;
    }
    Navigator.pop(context, val);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SingleChildScrollView(
          child: TextField(
            controller: _ctrl,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Passphrase',
              hintText: 'Min 6 characters',
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
        ],
      );
}

class _RestoreBackupDialog extends StatefulWidget {
  const _RestoreBackupDialog();

  @override
  State<_RestoreBackupDialog> createState() => _RestoreBackupDialogState();
}

class _RestoreBackupDialogState extends State<_RestoreBackupDialog> {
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
        title: const Text('Restore Backup'),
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

class _BundleUrlDialog extends StatefulWidget {
  const _BundleUrlDialog({required this.initialUrl});
  final String initialUrl;

  @override
  State<_BundleUrlDialog> createState() => _BundleUrlDialogState();
}

class _BundleUrlDialogState extends State<_BundleUrlDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialUrl);
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final url = _ctrl.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      setState(() => _error = 'Enter a valid https:// URL.');
      return;
    }
    Navigator.pop(context, url);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Remote Bundle URL'),
        content: SingleChildScrollView(
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              hintText: 'https://.../cuims_bundle.json',
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(onPressed: _submit, child: const Text('Update')),
        ],
      );
}
