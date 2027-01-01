import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../features/mess/mess_menu_models.dart';
import 'academic_calendar_engine.dart';
import 'duo_service.dart';
import 'widget_deep_link.dart';
import 'widget_snapshot_builder.dart';

/// Synchronizes precomputed offline widget snapshots into native shared storage
/// (Android `SharedPreferences("HomeWidgetPreferences")` and iOS App Group
/// `UserDefaults(suiteName: "group.com.cupulse.cuPulse")` + container fallback)
/// and forwards `unify://` widget deep links into Flutter.
class WidgetSyncService {
  const WidgetSyncService._();

  static const String androidWidgetName = 'widget.CuPulseTimetableWidget';
  static const List<String> allAndroidWidgetNames = [
    'widget.CuPulseTimetableWidget',
    'widget.UnifyMessWidget',
    'widget.UnifyMessSmallWidget',
    'widget.UnifyAttendanceWidget',
    'widget.UnifyDuoWidget',
  ];
  static const String iosAppGroupId = 'group.com.cupulse.cuPulse';
  static const String snapshotKey = 'unify_widget_snapshot_v1';
  static const String legacyTimetableKey = 'timetable_data';
  static const String channelName = 'com.cupulse.academics/widget_bridge';

  static const MethodChannel _channel = MethodChannel(channelName);
  static void Function(WidgetDeepLinkTarget target)? _deepLinkHandler;
  static WidgetDeepLinkTarget? _pendingTarget;
  static bool _channelBound = false;

  static void _ensureChannelBound() {
    if (_channelBound) return;
    _channelBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink') {
        final raw = call.arguments as String?;
        _dispatchUri(raw);
      }
      return null;
    });
  }

  static void _dispatchUri(String? rawUri) {
    final target = WidgetDeepLink.parse(rawUri);
    if (target == null) return;
    final handler = _deepLinkHandler;
    if (handler != null) {
      handler(target);
    } else {
      _pendingTarget = target;
    }
  }

  /// Registers the active Flutter deep-link handler, checks for a cold-launch
  /// widget URI once, and flushes any buffered target.
  static Future<void> setDeepLinkHandler(
    void Function(WidgetDeepLinkTarget target)? handler,
  ) async {
    _deepLinkHandler = handler;
    if (handler == null) return;
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    _ensureChannelBound();
    if (_pendingTarget != null) {
      final t = _pendingTarget!;
      _pendingTarget = null;
      handler(t);
    }
    try {
      final initial = await _channel.invokeMethod<String>('getInitialDeepLink');
      if (initial != null && initial.isNotEmpty) {
        _dispatchUri(initial);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[WidgetSyncService] getInitialDeepLink skipped: $e');
      }
    }
  }

  /// Builds and pushes the complete offline widget snapshot to native storage
  /// and reloads all Home & Lock Screen widget providers/timelines.
  static Future<void> syncSnapshot({
    required AcademicSnapshot? snapshot,
    required AppPreferences prefs,
    WeeklyMessMenu? messMenu,
    AcademicCalendar? academicCalendar,
    List<String> importantMessages = const [],
    DuoLinkState? duoState,
  }) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    _ensureChannelBound();
    try {
      final payload = WidgetSnapshotBuilder.buildJson(
        snapshot: snapshot,
        prefs: prefs,
        messMenu: messMenu,
        academicCalendar: academicCalendar,
        importantMessages: importantMessages,
        duoState: duoState,
      );
      await _channel.invokeMethod<void>('saveSnapshot', {'json': payload});
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[WidgetSyncService] syncSnapshot skipped: $e');
      }
    }
  }

  /// Clears all cached student data from widget storage immediately on sign-out
  /// so widgets display `"Sign in to Unify"` with zero stale academic info.
  static Future<void> clearSnapshot() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    _ensureChannelBound();
    try {
      final signedOutPayload = WidgetSnapshotBuilder.buildSignedOutJson();
      await _channel.invokeMethod<void>(
        'clearSnapshot',
        {'signedOutJson': signedOutPayload},
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[WidgetSyncService] clearSnapshot skipped: $e');
      }
    }
  }
}
