import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    File? tempFile;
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
      tempFile = File(p.join(dir.path, 'Unify_Backup_$ts.cuabak'));
      await tempFile.writeAsString(env);
      await Share.shareXFiles(
        [XFile(tempFile.path, mimeType: 'application/octet-stream')],
        subject: 'Unify Encrypted Backup (.cuabak)',
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Encrypted backup exported.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not export backup. Please try again.'),
          ),
        );
      }
    } finally {
      if (tempFile != null && await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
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
            content: Text(
              'Could not restore backup. Check passphrase or file content.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _editBundle(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final url = await showDialog<String>(
      context: context,
      builder: (_) => _BundleUrlDialog(initialUrl: current),
    );
    if (url == null) return;
    final res =
        await ref.read(appControllerProvider.notifier).refreshRemoteBundle(url);
    if (!context.mounted) return;
    if (res.usedFallback) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.error ?? 'Failed to load remote bundle.')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Updated to bundle v${res.bundle.bundleVersion}.'),
        ),
      );
    }
  }

  Future<void> _showGlobalGoalSheet(
    BuildContext context,
    AppPreferences prefs,
    AppController ctrl,
  ) {
    HapticFeedback.selectionClick();
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _GlobalGoalSheet(
        initialGoal: prefs.targetAttendance.round().clamp(60, 95),
        onChanged: (g) =>
            ctrl.updatePreferences(prefs.copyWith(targetAttendance: g.toDouble())),
      ),
    );
  }

  Future<void> _showBackupSheet(BuildContext context, WidgetRef ref) {
    HapticFeedback.selectionClick();
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: CuPalette.cardBg(ctx),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: CuPalette.cardBorder(ctx),
            width: 0.6,
          ),
        ),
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
              'Encrypted Backup (.cuabak)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: CuPalette.label(ctx),
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CuAppIconBadge(
                icon: Icons.upload_rounded,
                color: CuPalette.blue(ctx),
                size: 28,
                iconSize: 16,
              ),
              title: const Text('Export Backup (.cuabak)'),
              onTap: () {
                Navigator.pop(ctx);
                _exportBackup(context, ref);
              },
            ),
            Divider(height: 0.6, color: CuPalette.separator(ctx)),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CuAppIconBadge(
                icon: Icons.restore_rounded,
                color: CuPalette.green(ctx),
                size: 28,
                iconSize: 16,
              ),
              title: const Text('Restore Backup'),
              onTap: () {
                Navigator.pop(ctx);
                _restoreBackup(context, ref);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDiagnosticsSheet(
    BuildContext context,
    WidgetRef ref,
    AppState state,
    AppController ctrl,
  ) {
    HapticFeedback.selectionClick();
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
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
              'Sync Diagnostics & Rate Guard',
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: CuPalette.label(ctx),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Sliding-window guard keeps page requests safely spaced (min 4.2s gap · max 2 pages / 9.5s) to prevent CUIMS session throttling.',
              style: TextStyle(
                fontSize: 12.5,
                color: CuPalette.secondaryLabel(ctx),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CuAppIconBadge(
                icon: Icons.cloud_download_outlined,
                color: CuPalette.indigoColor(ctx),
                size: 28,
                iconSize: 16,
              ),
              title: Text('Bundle v${state.bundle?.bundleVersion ?? 1}'),
              subtitle: const Text('Tap to update remote bundle URL'),
              trailing: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: CuPalette.tertiaryLabel(ctx),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _editBundle(context, ref, state.preferences.remoteBundleUrl);
              },
            ),
            if (state.syncWarnings.isNotEmpty) ...[
              Divider(height: 0.6, color: CuPalette.separator(ctx)),
              const SizedBox(height: 8),
              Text(
                'Recent warnings: ${state.syncWarnings.join(' · ')}',
                style: TextStyle(
                  fontSize: 12,
                  color: CuPalette.orange(ctx),
                ),
              ),
            ],
            if (kDebugMode) ...[
              Divider(height: 0.6, color: CuPalette.separator(ctx)),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                secondary: CuAppIconBadge(
                  icon: Icons.bug_report_outlined,
                  color: CuPalette.purple(ctx),
                  size: 28,
                  iconSize: 16,
                ),
                title: const Text('Capture Debug Diagnostics'),
                subtitle: const Text('DEBUG ONLY · no passwords stored'),
                value: state.debugCaptureEnabled,
                onChanged: (v) {
                  ctrl.setDebugCaptureEnabled(v);
                  Navigator.pop(ctx);
                },
              ),
              Divider(height: 0.6, color: CuPalette.separator(ctx)),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CuAppIconBadge(
                  icon: Icons.troubleshoot_outlined,
                  color: CuPalette.teal(ctx),
                  size: 28,
                  iconSize: 16,
                ),
                title: const Text('Run All-Tabs Verification Probe'),
                subtitle: Text(
                  state.isProbeRunning
                      ? (state.syncStage.isNotEmpty
                          ? state.syncStage
                          : 'Running verification probe...')
                      : 'DEBUG ONLY · 12-tab sliding-window capture',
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
                        Navigator.pop(ctx);
                        final messenger = ScaffoldMessenger.of(context);
                        if (!state.hasSession) {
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
            ],
          ],
        ),
          ),
        ),
      ),
    );
  }

  static String _stayModeLabel(String mode) => switch (mode) {
        'boys' => 'Boys Hostel',
        'girls' => 'Girls Hostel',
        'dayScholar' => 'Day Scholar',
        _ => 'Not set',
      };

  Future<void> _showStayModeSheet(
    BuildContext context,
    AppPreferences prefs,
    AppController ctrl,
  ) {
    HapticFeedback.selectionClick();
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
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
              'Hostel & Mess',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: CuPalette.label(ctx),
              ),
            ),
            const SizedBox(height: 8),
            for (final opt in const [
              ('boys', 'Boys Hostel', Icons.home_work_rounded),
              ('girls', 'Girls Hostel', Icons.home_work_outlined),
              ('dayScholar', 'Day Scholar', Icons.directions_bus_rounded),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CuAppIconBadge(
                  icon: opt.$3,
                  color: CuPalette.blue(ctx),
                  size: 28,
                  iconSize: 16,
                ),
                title: Text(opt.$2),
                trailing: prefs.stayMode == opt.$1
                    ? Icon(Icons.check_rounded, color: CuPalette.blue(ctx))
                    : null,
                onTap: () {
                  ctrl.updatePreferences(prefs.copyWith(stayMode: opt.$1));
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
          ),
        ),
      ),
    );
  }

  static String _relativeSyncTime(DateTime? dt) {
    if (dt == null) return 'Not synced';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final prefs = state.preferences;
    final ctrl = ref.read(appControllerProvider.notifier);

    final effectiveTheme = prefs.themeChoice == AppThemeChoice.system
        ? (CuPalette.isDark(context) ? AppThemeChoice.dark : AppThemeChoice.light)
        : prefs.themeChoice;

    final snap = state.snapshot;
    final syncSectionsOk = snap == null
        ? 0
        : [
            snap.attendance.isNotEmpty,
            snap.timetable.isNotEmpty,
            snap.marks.isNotEmpty,
            snap.results.isNotEmpty,
            snap.courses.isNotEmpty,
            snap.dateSheet.isNotEmpty,
            snap.feeSummary != null,
            snap.hostel != null,
            snap.notices.isNotEmpty,
            snap.profile.uid.isNotEmpty,
            snap.leaves.isNotEmpty,
            snap.moocCoordinators.isNotEmpty,
          ].where((ok) => ok).length;

    final syncSummary = state.isSyncing
        ? 'Syncing...'
        : '$syncSectionsOk/12 OK · ${_relativeSyncTime(snap?.fetchedAt)}';

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          6,
          16,
          28 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          // APPEARANCE
          const CuSectionHeader(
            title: 'Appearance',
            padding: EdgeInsets.fromLTRB(4, 10, 4, 8),
          ),
          CuInsetGroupedList(
            dividerIndent: 52,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CuAppIconBadge(
                          icon: Icons.palette_rounded,
                          color: CuPalette.indigoColor(context),
                          size: 28,
                          iconSize: 16,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Theme',
                            style: CuType.rowTitle.copyWith(
                              fontSize: 15,
                              color: CuPalette.label(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    CuSegmentedControl<AppThemeChoice>(
                      segments: const [
                        (AppThemeChoice.light, 'Light'),
                        (AppThemeChoice.dark, 'Dark'),
                        (AppThemeChoice.amoled, 'AMOLED'),
                      ],
                      selected: effectiveTheme,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        ctrl.updatePreferences(prefs.copyWith(themeChoice: v));
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.schedule_rounded,
                    color: CuPalette.blue(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    '24-Hour Time',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  subtitle: Text(
                    'Use 13:40 instead of 1:40 PM',
                    style: TextStyle(
                      fontSize: 12,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                  value: prefs.use24HourTime,
                  onChanged: (v) =>
                      ctrl.updatePreferences(prefs.copyWith(use24HourTime: v)),
                ),
              ),
            ],
          ),

          // ACADEMICS & PRIVACY
          const CuSectionHeader(
            title: 'Academics & Privacy',
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
          ),
          CuInsetGroupedList(
            dividerIndent: 52,
            children: [
              InkWell(
                onTap: () => _showGlobalGoalSheet(context, prefs, ctrl),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      CuAppIconBadge(
                        icon: Icons.flag_rounded,
                        color: CuPalette.green(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Global Attendance Goal',
                          style: CuType.rowTitle.copyWith(
                            fontSize: 15,
                            color: CuPalette.label(context),
                          ),
                        ),
                      ),
                      Text(
                        '${prefs.targetAttendance.round()}%',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: CuPalette.secondaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.visibility_off_rounded,
                    color: CuPalette.purple(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'Privacy Masking',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  subtitle: Text(
                    'Blur % and GPA across app',
                    style: TextStyle(
                      fontSize: 12,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                  value: prefs.hideCgpa,
                  onChanged: (v) =>
                      ctrl.updatePreferences(prefs.copyWith(hideCgpa: v)),
                ),
              ),
              InkWell(
                onTap: () => _showStayModeSheet(context, prefs, ctrl),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      CuAppIconBadge(
                        icon: Icons.home_work_rounded,
                        color: CuPalette.blue(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Hostel & Mess',
                          style: CuType.rowTitle.copyWith(
                            fontSize: 15,
                            color: CuPalette.label(context),
                          ),
                        ),
                      ),
                      Text(
                        _stayModeLabel(prefs.stayMode),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: CuPalette.secondaryLabel(context),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ],
                  ),
                ),
              ),
              if (!prefs.isDayScholar)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    secondary: CuAppIconBadge(
                      icon: Icons.wb_sunny_rounded,
                      color: CuPalette.orange(context),
                      size: 28,
                      iconSize: 16,
                    ),
                    title: Text(
                      'Mess QR Max Brightness',
                      style: CuType.rowTitle.copyWith(
                        fontSize: 15,
                        color: CuPalette.label(context),
                      ),
                    ),
                    value: prefs.messMaxBrightness,
                    onChanged: (v) => ctrl.updatePreferences(
                      prefs.copyWith(messMaxBrightness: v),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.fingerprint_rounded,
                    color: CuPalette.teal(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'App Lock',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  value: prefs.biometricLockEnabled,
                  onChanged: (v) async {
                    if (v) {
                      final supported =
                          await LocalAuthentication().isDeviceSupported();
                      if (!supported && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Set up a phone PIN or biometric lock in device settings first.',
                            ),
                          ),
                        );
                        return;
                      }
                    }
                    await ctrl.updatePreferences(
                      prefs.copyWith(biometricLockEnabled: v),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.auto_fix_high_rounded,
                    color: CuPalette.indigoColor(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'Auto-solve CAPTCHA',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  value: prefs.autoSolveCaptcha,
                  onChanged: (v) => ctrl.updatePreferences(
                    prefs.copyWith(autoSolveCaptcha: v),
                  ),
                ),
              ),
            ],
          ),

          // NOTIFICATIONS
          const CuSectionHeader(
            title: 'Notifications',
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
          ),
          CuInsetGroupedList(
            dividerIndent: 52,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.notifications_active_rounded,
                    color: CuPalette.red(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'Class Reminders',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  value: prefs.classRemindersEnabled,
                  onChanged: (v) async {
                    if (v) {
                      final granted =
                          await NotificationService.instance.requestPermission();
                      if (!granted && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Enable notifications in Settings to receive class reminders.',
                            ),
                          ),
                        );
                      }
                    }
                    await ctrl.updatePreferences(
                      prefs.copyWith(classRemindersEnabled: v),
                    );
                  },
                ),
              ),
              IgnorePointer(
                ignoring: !prefs.classRemindersEnabled,
                child: Opacity(
                  opacity: prefs.classRemindersEnabled ? 1.0 : 0.45,
                  child: InkWell(
                    key: const ValueKey('settings-reminder-lead-row'),
                    onTap: prefs.classRemindersEnabled
                        ? () => _showReminderLeadPicker(
                              context,
                              prefs: prefs,
                              ctrl: ctrl,
                            )
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          CuAppIconBadge(
                            icon: Icons.timer_outlined,
                            color: CuPalette.orange(context),
                            size: 28,
                            iconSize: 16,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Remind before class',
                              style: CuType.rowTitle.copyWith(
                                fontSize: 15,
                                color: CuPalette.label(context),
                              ),
                            ),
                          ),
                          Text(
                            prefs.classRemindersEnabled
                                ? '${prefs.classReminderMinutes} min before'
                                : 'Off',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: CuPalette.secondaryLabel(context),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: CuPalette.tertiaryLabel(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.event_available_rounded,
                    color: CuPalette.indigoColor(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'Exam Reminders',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  subtitle: Text(
                    '8 PM evening before & 1h prior',
                    style: TextStyle(
                      fontSize: 12,
                      color: CuPalette.secondaryLabel(context),
                    ),
                  ),
                  value: prefs.examRemindersEnabled,
                  onChanged: (v) async {
                    if (v) {
                      await NotificationService.instance.requestPermission();
                    }
                    await ctrl.updatePreferences(
                      prefs.copyWith(examRemindersEnabled: v),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.assessment_rounded,
                    color: CuPalette.green(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'Marks & Result Alerts',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  value: prefs.marksAlertsEnabled,
                  onChanged: (v) async {
                    if (v) {
                      await NotificationService.instance.requestPermission();
                    }
                    await ctrl.updatePreferences(
                      prefs.copyWith(marksAlertsEnabled: v),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.warning_amber_rounded,
                    color: CuPalette.orange(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'Attendance Warnings',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  value: prefs.attendanceWarningsEnabled,
                  onChanged: (v) async {
                    if (v) {
                      await NotificationService.instance.requestPermission();
                    }
                    await ctrl.updatePreferences(
                      prefs.copyWith(attendanceWarningsEnabled: v),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: CuAppIconBadge(
                    icon: Icons.campaign_rounded,
                    color: CuPalette.blue(context),
                    size: 28,
                    iconSize: 16,
                  ),
                  title: Text(
                    'Notices & Fee Alerts',
                    style: CuType.rowTitle.copyWith(
                      fontSize: 15,
                      color: CuPalette.label(context),
                    ),
                  ),
                  value: prefs.noticesFeeAlertsEnabled,
                  onChanged: (v) async {
                    if (v) {
                      await NotificationService.instance.requestPermission();
                    }
                    await ctrl.updatePreferences(
                      prefs.copyWith(noticesFeeAlertsEnabled: v),
                    );
                  },
                ),
              ),
            ],
          ),

          // SYNC & DIAGNOSTICS
          const CuSectionHeader(
            title: 'Sync & Diagnostics',
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
          ),
          CuInsetGroupedList(
            dividerIndent: 52,
            children: [
              InkWell(
                onTap: state.isSyncing
                    ? null
                    : () async {
                        final res = await ctrl.refreshFullAllTabs(
                          bypassCooldown: true,
                        );
                        if (!context.mounted) return;
                        final warns = res.dataOrNull?.syncWarnings.length ?? 0;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              res.isOk
                                  ? 'All tabs synced${warns > 0 ? " ($warns warning(s))" : ""}.'
                                  : (res.failureOrNull?.message ??
                                      'Sync failed.'),
                            ),
                          ),
                        );
                      },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      CuAppIconBadge(
                        icon: Icons.sync_rounded,
                        color: CuPalette.green(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Sync Status',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: CuType.rowTitle.copyWith(
                            fontSize: 15,
                            color: CuPalette.label(context),
                          ),
                        ),
                      ),
                      if (state.syncWarnings.isEmpty && !state.isSyncing)
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.only(right: 5),
                          decoration: BoxDecoration(
                            color: CuPalette.green(context),
                            shape: BoxShape.circle,
                          ),
                        ),
                      Flexible(
                        child: Text(
                          syncSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: CuPalette.secondaryLabel(context),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                key: const ValueKey('settings-auto-sync-row'),
                onTap: () => _showAutoSyncSheet(context, prefs, ctrl),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      CuAppIconBadge(
                        icon: Icons.schedule_send_rounded,
                        color: CuPalette.blue(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Auto-sync',
                          style: CuType.rowTitle.copyWith(
                            fontSize: 15,
                            color: CuPalette.label(context),
                          ),
                        ),
                      ),
                      Text(
                        prefs.backgroundSyncHours == 0
                            ? 'Off'
                            : '${prefs.backgroundSyncHours}h',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: CuPalette.secondaryLabel(context),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // BACKUP & DATA
          const CuSectionHeader(
            title: 'Backup & Data',
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
          ),
          CuInsetGroupedList(
            dividerIndent: 52,
            children: [
              InkWell(
                onTap: () => _showBackupSheet(context, ref),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      CuAppIconBadge(
                        icon: Icons.enhanced_encryption_rounded,
                        color: CuPalette.blue(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Encrypted Backup (.cuabak)',
                              style: CuType.rowTitle.copyWith(
                                fontSize: 15,
                                color: CuPalette.label(context),
                              ),
                            ),
                            Text(
                              'Export or restore local data',
                              style: TextStyle(
                                fontSize: 12,
                                color: CuPalette.secondaryLabel(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: CuPalette.tertiaryLabel(context),
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                onTap: () async {
                  final ok = await _confirmAction(
                    context,
                    title: 'Sign out?',
                    body:
                        'Clears cached academic snapshots and alerts from this device.',
                    confirmLabel: 'Sign out',
                  );
                  if (!ok) return;
                  await ctrl.signOut(wipeLocalData: false);
                  if (context.mounted) context.go('/login');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      CuAppIconBadge(
                        icon: Icons.logout_rounded,
                        color: CuPalette.orange(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Sign out',
                          style: CuType.rowTitle.copyWith(
                            fontSize: 15,
                            color: CuPalette.label(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              InkWell(
                onTap: () async {
                  final ok = await _confirmAction(
                    context,
                    title: 'Reset all data?',
                    body:
                        'Deletes all cached snapshots, alerts, tasks, and settings.',
                    confirmLabel: 'Reset',
                  );
                  if (!ok) return;
                  await ctrl.signOut(wipeLocalData: true);
                  if (context.mounted) context.go('/login');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      CuAppIconBadge(
                        icon: Icons.delete_forever_rounded,
                        color: CuPalette.red(context),
                        size: 28,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Reset Local Data',
                          style: CuType.rowTitle.copyWith(
                            fontSize: 15,
                            color: CuPalette.red(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          _DiagnosticsFooterEasterEgg(
            onUnlocked: () => _showDiagnosticsSheet(context, ref, state, ctrl),
          ),
        ],
      ),
    );
  }
}

/// Hidden 5-tap trigger on the Settings footer so backend diagnostics remain
/// reachable for developers without exposing them in the student Settings list.
class _DiagnosticsFooterEasterEgg extends StatefulWidget {
  const _DiagnosticsFooterEasterEgg({required this.onUnlocked});
  final VoidCallback onUnlocked;

  @override
  State<_DiagnosticsFooterEasterEgg> createState() =>
      _DiagnosticsFooterEasterEggState();
}

class _DiagnosticsFooterEasterEggState
    extends State<_DiagnosticsFooterEasterEgg> {
  int _tapCount = 0;
  DateTime? _lastTapAt;

  void _handleTap() {
    final now = DateTime.now();
    if (_lastTapAt == null ||
        now.difference(_lastTapAt!) > const Duration(milliseconds: 2500)) {
      _tapCount = 1;
    } else {
      _tapCount += 1;
    }
    _lastTapAt = now;
    if (_tapCount >= 5) {
      _tapCount = 0;
      _lastTapAt = null;
      HapticFeedback.lightImpact();
      widget.onUnlocked();
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            'Unify · Unified Campus Hub\nIndependent student-built tool. Not affiliated with Chandigarh University.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: CuPalette.secondaryLabel(context),
            ),
          ),
        ),
      );
}

class _GlobalGoalSheet extends StatefulWidget {
  const _GlobalGoalSheet({
    required this.initialGoal,
    required this.onChanged,
  });

  final int initialGoal;
  final ValueChanged<int> onChanged;

  @override
  State<_GlobalGoalSheet> createState() => _GlobalGoalSheetState();
}

class _GlobalGoalSheetState extends State<_GlobalGoalSheet> {
  late double _value = widget.initialGoal.toDouble();

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        decoration: BoxDecoration(
          color: CuPalette.cardBg(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: CuPalette.cardBorder(context), width: 0.6),
        ),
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
                  color: CuPalette.secondaryFill(context),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Row(
              children: [
                Text(
                  'Global Attendance Goal',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(context),
                  ),
                ),
                const Spacer(),
                Text(
                  '${_value.round()}%',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.blue(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Slider(
              value: _value,
              min: 60,
              max: 95,
              divisions: 7,
              onChanged: (v) {
                setState(() => _value = v);
                widget.onChanged(v.round());
              },
            ),
          ],
        ),
      );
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

Future<void> _showReminderLeadPicker(
  BuildContext context, {
  required AppPreferences prefs,
  required AppController ctrl,
}) async {
  HapticFeedback.selectionClick();
  const options = <(int?, String)>[
    (5, '5 min before'),
    (10, '10 min before'),
    (15, '15 min before'),
    (30, '30 min before'),
    (null, 'Off'),
  ];

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final isDark = CuPalette.isDark(ctx);
      final blue = CuPalette.blue(ctx);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          0,
          12,
          16 + MediaQuery.paddingOf(ctx).bottom,
        ),
        child: Material(
          color: CuPalette.cardBg(ctx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: CuPalette.cardBorder(ctx), width: 0.6),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 8),
                  decoration: BoxDecoration(
                    color: CuPalette.secondaryFill(ctx),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Remind before class',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CuPalette.label(ctx),
                  ),
                ),
              ),
              Divider(height: 0.6, color: CuPalette.separator(ctx)),
              for (var i = 0; i < options.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 0.6,
                    indent: 16,
                    color: CuPalette.separator(ctx),
                  ),
                () {
                  final (mins, label) = options[i];
                  final isSelected = mins == null
                      ? !prefs.classRemindersEnabled
                      : (prefs.classRemindersEnabled &&
                          prefs.classReminderMinutes == mins);
                  return ListTile(
                    title: Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: mins == null && !isDark
                            ? CuPalette.red(ctx)
                            : (isSelected ? blue : CuPalette.label(ctx)),
                      ),
                    ),
                    trailing: isSelected
                        ? Icon(Icons.check_rounded, size: 20, color: blue)
                        : null,
                    onTap: () async {
                      HapticFeedback.selectionClick();
                      Navigator.of(ctx).pop();
                      if (mins == null) {
                        await ctrl.updatePreferences(
                          prefs.copyWith(classRemindersEnabled: false),
                        );
                      } else {
                        await ctrl.updatePreferences(
                          prefs.copyWith(
                            classRemindersEnabled: true,
                            classReminderMinutes: mins,
                          ),
                        );
                      }
                    },
                  );
                }(),
              ],
            ],
            ),
          ),
        ),
      );
    },
  );
}

Future<void> _showAutoSyncSheet(
  BuildContext context,
  AppPreferences prefs,
  AppController ctrl,
) async {
  HapticFeedback.selectionClick();
  const options = <(int, String)>[
    (0, 'Off'),
    (3, 'Every 3 hours'),
    (6, 'Every 6 hours'),
    (12, 'Every 12 hours'),
  ];

  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final blue = CuPalette.blue(ctx);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          0,
          12,
          16 + MediaQuery.paddingOf(ctx).bottom,
        ),
        child: Material(
          color: CuPalette.cardBg(ctx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: CuPalette.cardBorder(ctx), width: 0.6),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 8),
                    decoration: BoxDecoration(
                      color: CuPalette.secondaryFill(ctx),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    'Auto-sync',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: CuPalette.label(ctx),
                    ),
                  ),
                ),
                Divider(height: 0.6, color: CuPalette.separator(ctx)),
                for (var i = 0; i < options.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 0.6,
                      indent: 16,
                      color: CuPalette.separator(ctx),
                    ),
                  () {
                    final (hours, label) = options[i];
                    final isSelected = prefs.backgroundSyncHours == hours;
                    return ListTile(
                      title: Text(
                        label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected ? blue : CuPalette.label(ctx),
                        ),
                      ),
                      trailing: isSelected
                          ? Icon(Icons.check_rounded, size: 20, color: blue)
                          : null,
                      onTap: () async {
                        HapticFeedback.selectionClick();
                        Navigator.of(ctx).pop();
                        await ctrl.updatePreferences(
                          prefs.copyWith(backgroundSyncHours: hours),
                        );
                      },
                    );
                  }(),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
