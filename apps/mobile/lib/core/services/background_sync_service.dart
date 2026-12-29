import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:workmanager/workmanager.dart';
import 'notification_service.dart';
import 'secure_credentials.dart';
import 'widget_sync_service.dart';

const String kPeriodicSyncTask = 'cu_pulse_periodic_sync';

void _bgLog(String msg, [Object? err]) {
  if (kDebugMode) {
    debugPrint('[BackgroundSync] $msg${err == null ? "" : ": $err"}');
  }
}

@pragma('vm:entry-point')
void cuPulseCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != kPeriodicSyncTask) return true;
    AcademicDatabase? db;
    try {
      final creds = SecureCredentialsStore();
      final dbKey = await creds.getOrCreateDatabaseKey();
      final dir = await getApplicationDocumentsDirectory();
      db = AcademicDatabase.openFile(
        p.join(dir.path, 'cu_pulse_v1.db'),
        FieldCipher(dbKey),
      );
      final prefs = db.loadPreferences();

      if (prefs.portalId == 'cuims_demo') {
        final demo = DemoPortalAdapter();
        final snapRes = await demo.fetchFullSnapshot();
        if (snapRes.isOk) {
          await WidgetSyncService.pushTimetable(snapRes.dataOrNull!.timetable);
        }
        return true;
      }

      // Respect configured remote bundle URL with strict host allowlisting.
      final bundleRaw = await rootBundle.loadString('assets/cuims_bundle.json');
      var bundle = PortalBundle.fromJsonString(bundleRaw);
      if (prefs.remoteBundleUrl.startsWith('https://')) {
        final res = await RemoteBundleLoader().fetch(
          bundleUrl: prefs.remoteBundleUrl,
          fallback: bundle,
          allowedBaseUrlHosts: CuimsMohaliAdapter.pinnedHosts,
        );
        bundle = res.bundle;
        if (res.usedFallback && res.error != null) {
          _bgLog('Remote bundle fallback used: ${res.error}');
        }
      }

      // Hydrate encrypted session cookies so background sync never spams CAPTCHAs.
      final adapter = CuimsMohaliAdapter(bundle: bundle);
      final savedCookies = await creds.readSessionCookies();
      if (savedCookies == null || savedCookies.isEmpty) {
        _bgLog('No saved session cookies; skipping background sync');
        return true;
      }
      adapter.hydrateCookiesJson(savedCookies);

      if (await adapter.hasValidSession()) {
        final prev = await db.loadSnapshot(prefs.portalId);
        final snapRes = await adapter.fetchFullSnapshot(previousSnapshot: prev);
        if (snapRes.isOk) {
          final snap = snapRes.dataOrNull!;
          await creds.saveSessionCookies(adapter.exportCookiesJson());
          final alerts = await db.saveSnapshot(snap);
          await WidgetSyncService.pushTimetable(snap.timetable);
          if (alerts.isNotEmpty) {
            await NotificationService.instance.initialize();
            await NotificationService.instance.showDeltaAlerts(alerts);
          }
          if (snap.syncWarnings.isNotEmpty) {
            _bgLog('Partial sync warnings: ${snap.syncWarnings.join("; ")}');
          }
        } else {
          _bgLog('Sync failed: ${snapRes.failureOrNull?.message}');
        }
      } else {
        _bgLog('CUIMS session expired; skipping background fetch');
      }
    } catch (e) {
      _bgLog('Background task failed gracefully', e);
    } finally {
      db?.close();
    }
    return true;
  });
}

class BackgroundSyncService {
  const BackgroundSyncService._();

  static Future<void> initialize() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await Workmanager().initialize(cuPulseCallbackDispatcher);
    } catch (e) {
      _bgLog('initialize failed', e);
    }
  }

  static Future<void> schedule(int intervalHours) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await Workmanager().cancelByUniqueName(kPeriodicSyncTask);
      if (intervalHours <= 0) return;
      final freq = Duration(hours: intervalHours.clamp(1, 24));
      await Workmanager().registerPeriodicTask(
        kPeriodicSyncTask,
        kPeriodicSyncTask,
        frequency: freq,
        // Wait one full interval before the first background run so it never
        // collides with the active post-login sync session.
        initialDelay: freq,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (e) {
      _bgLog('schedule failed', e);
    }
  }
}
