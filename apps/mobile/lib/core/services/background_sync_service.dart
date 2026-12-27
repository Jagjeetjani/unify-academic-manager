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

@pragma('vm:entry-point')
void cuPulseCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task != kPeriodicSyncTask) return true;
    try {
      final creds = SecureCredentialsStore();
      final dbKey = await creds.getOrCreateDatabaseKey();
      final dir = await getApplicationDocumentsDirectory();
      final db = AcademicDatabase.openFile(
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
        db.close();
        return true;
      }

      // For live CUIMS, only check if session cookie is still active (never spam CAPTCHAs in background).
      final bundleRaw = await rootBundle.loadString('assets/cuims_bundle.json');
      final bundle = PortalBundle.fromJsonString(bundleRaw);
      final adapter = CuimsMohaliAdapter(bundle: bundle);
      if (await adapter.hasValidSession()) {
        final snapRes = await adapter.fetchFullSnapshot();
        if (snapRes.isOk) {
          final snap = snapRes.dataOrNull!;
          final alerts = await db.saveSnapshot(snap);
          await WidgetSyncService.pushTimetable(snap.timetable);
          if (alerts.isNotEmpty) {
            await NotificationService.instance.initialize();
            await NotificationService.instance.showDeltaAlerts(alerts);
          }
        }
      }
      db.close();
    } catch (_) {
      // Background tasks fail gracefully without disturbing the user.
    }
    return true;
  });
}

class BackgroundSyncService {
  const BackgroundSyncService._();

  static Future<void> initialize() async {
    try {
      await Workmanager().initialize(cuPulseCallbackDispatcher);
    } catch (_) {}
  }

  static Future<void> schedule(int intervalHours) async {
    try {
      await Workmanager().cancelByUniqueName(kPeriodicSyncTask);
      if (intervalHours <= 0) return;
      await Workmanager().registerPeriodicTask(
        kPeriodicSyncTask,
        kPeriodicSyncTask,
        frequency: Duration(hours: intervalHours.clamp(1, 24)),
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (_) {}
  }
}
