import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:workmanager/workmanager.dart';
import '../../features/mess/mess_menu_service.dart';
import 'academic_calendar_engine.dart';
import 'academic_calendar_service.dart';
import 'secure_credentials.dart';
import 'widget_snapshot_builder.dart';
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

      // Respect configured remote bundle URL with strict host allowlisting
      // and optional Ed25519 detached signature verification.
      final bundleRaw = await rootBundle.loadString('assets/cuims_bundle.json');
      var bundle = PortalBundle.fromJsonString(bundleRaw);
      if (prefs.remoteBundleUrl.startsWith('https://')) {
        const pinnedKey = String.fromEnvironment('UNIFY_BUNDLE_PUBKEY_B64');
        const pinnedSig = String.fromEnvironment('UNIFY_BUNDLE_SIG_URL');
        final res = await RemoteBundleLoader().fetch(
          bundleUrl: prefs.remoteBundleUrl,
          fallback: bundle,
          signatureUrl: pinnedSig.isEmpty ? null : pinnedSig,
          ed25519PublicKeyBase64: pinnedKey.isEmpty ? null : pinnedKey,
          allowedBaseUrlHosts: CuimsMohaliAdapter.pinnedHosts,
        );
        bundle = res.bundle;
        if (res.usedFallback && res.error != null) {
          _bgLog('Remote bundle fallback used: ${res.error}');
        }
      }

      // Avoid multi-tab dart:io scraping in the background isolate because CUIMS
      // strips Session["Menu"] and poisons sessions outside the Chromium WebView.
      // Only refresh the offline widget timetable and perform a lightweight
      // WebMethod session heartbeat (zero full .aspx bursts).
      final cachedSnap = await db.loadSnapshot(prefs.portalId);
      if (cachedSnap != null && Platform.isAndroid) {
        AcademicCalendar? cal;
        final calCache = File(p.join(dir.path, '.unify_academic_calendar.json'));
        if (await calCache.exists()) {
          cal = AcademicCalendar.tryParse(await calCache.readAsString());
        }
        cal ??= await const AcademicCalendarService().loadBundled();
        final payload = WidgetSnapshotBuilder.buildJson(
          snapshot: cachedSnap,
          prefs: prefs,
          messMenu: MessMenuService.tryParseCached(prefs.cachedMessMenuJson),
          academicCalendar: cal,
        );
        await HomeWidget.saveWidgetData<String>(
          WidgetSyncService.snapshotKey,
          payload,
        );
        for (final name in WidgetSyncService.allAndroidWidgetNames) {
          await HomeWidget.updateWidget(androidName: name);
        }
      }
      final savedCookies = await creds.readSessionCookies();
      if (savedCookies == null || savedCookies.isEmpty) {
        _bgLog('No saved session cookies; skipping background heartbeat');
        return true;
      }
      final adapter = CuimsMohaliAdapter(bundle: bundle);
      adapter.hydrateCookiesJson(savedCookies);
      final aliveRes = await adapter.postWebMethod(
        '/StudentHome.aspx/CUBITMessages',
        const {'Type': 'c'},
      );
      if (aliveRes.isErr) {
        _bgLog('Background heartbeat skipped: ${aliveRes.failureOrNull?.message}');
      } else {
        await creds.saveSessionCookies(adapter.exportCookiesJson());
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
