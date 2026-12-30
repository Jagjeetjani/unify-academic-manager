import 'dart:async';
import 'dart:io';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'firebase_bootstrap.dart';
import 'notification_service.dart';

/// Anonymous topic-based FCM push broadcast service (zero PII, zero tokens sent
/// to any backend). Gracefully degrades on unsigned iOS Sideloadly builds that
/// lack Push Notifications entitlement.
class FcmTopicService {
  FcmTopicService._();
  static final FcmTopicService instance = FcmTopicService._();

  static const String topicAllUsers = 'all_users';
  static const String topicHostelBoys = 'hostel_boys';
  static const String topicHostelGirls = 'hostel_girls';
  static const String topicDayScholars = 'day_scholars';

  static const Set<String> allowedPushRoutes = {
    '/home',
    '/notices',
    '/academics',
    '/academics?tab=marks',
    '/academics?tab=results',
    '/datesheet',
    '/contacts',
    '/attendance',
    '/timetable',
    '/fees',
    '/settings',
  };

  StreamSubscription<RemoteMessage>? _fgSub;
  StreamSubscription<RemoteMessage>? _openSub;
  String? _lastStayTopic;
  File? _topicFile;
  bool _topicLoaded = false;

  /// Resolves the mutually exclusive stay-mode FCM topic name.
  static String? stayModeTopic(AppPreferences prefs) {
    final mode = prefs.stayMode.trim().toLowerCase();
    if (prefs.isDayScholar || mode == 'dayscholar') return topicDayScholars;
    if (mode == 'girls') return topicHostelGirls;
    if (mode == 'boys') return topicHostelBoys;
    return null;
  }

  /// Computes exact `(unsubscribe, subscribe)` topic diffs when stay mode changes.
  static ({List<String> unsubscribe, List<String> subscribe}) computeTopicDiff({
    required String? previousStayTopic,
    required String? nextStayTopic,
  }) {
    final unsub = <String>[];
    final sub = <String>[];
    if (previousStayTopic != null &&
        previousStayTopic.isNotEmpty &&
        previousStayTopic != nextStayTopic) {
      unsub.add(previousStayTopic);
    }
    if (nextStayTopic != null &&
        nextStayTopic.isNotEmpty &&
        nextStayTopic != previousStayTopic) {
      sub.add(nextStayTopic);
    }
    return (unsubscribe: unsub, subscribe: sub);
  }

  /// Validates and extracts a safe internal route from push message `data`.
  static String? resolveAllowedRoute(Map<String, dynamic> data) {
    final raw = data['route']?.toString().trim() ?? '';
    if (raw.isEmpty) return null;
    if (allowedPushRoutes.contains(raw)) return raw;
    return null;
  }

  Future<void> _ensureTopicLoaded() async {
    if (_topicLoaded) return;
    _topicLoaded = true;
    try {
      final dir = await getApplicationDocumentsDirectory();
      _topicFile = File(p.join(dir.path, '.unify_fcm_stay_topic.txt'));
      if (await _topicFile!.exists()) {
        final saved = (await _topicFile!.readAsString()).trim();
        _lastStayTopic = saved.isEmpty ? null : saved;
      }
    } catch (_) {}
  }

  Future<void> initialize({
    required AppPreferences prefs,
    required void Function(String route) onRouteTap,
  }) async {
    if (!FirebaseBootstrap.isAvailable) return;
    try {
      final messaging = FirebaseMessaging.instance;

      // Safe on iOS Sideloadly without Push entitlement — errors caught silently.
      try {
        await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[FcmTopicService] requestPermission skipped: $e');
        }
      }

      // Wire deep-link taps for cold launch and warm background resume.
      try {
        final initial = await messaging.getInitialMessage();
        if (initial != null) {
          final route = resolveAllowedRoute(initial.data);
          if (route != null) onRouteTap(route);
        }
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[FcmTopicService] getInitialMessage skipped: $e');
        }
      }

      await _openSub?.cancel();
      _openSub = FirebaseMessaging.onMessageOpenedApp.listen(
        (msg) {
          final route = resolveAllowedRoute(msg.data);
          if (route != null) onRouteTap(route);
        },
        onError: (_) {},
      );

      await _fgSub?.cancel();
      _fgSub = FirebaseMessaging.onMessage.listen(
        (msg) {
          final notif = msg.notification;
          final title = notif?.title?.trim() ??
              msg.data['title']?.toString().trim() ??
              'Unify';
          final body =
              notif?.body?.trim() ?? msg.data['body']?.toString().trim() ?? '';
          if (body.isEmpty) return;
          final route = resolveAllowedRoute(msg.data);
          unawaited(
            NotificationService.instance.showRemoteBroadcast(
              title: title,
              body: body,
              route: route,
            ),
          );
        },
        onError: (_) {},
      );

      await syncTopics(prefs: prefs, subscribeAllUsers: true);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FcmTopicService] initialize skipped (sideload fallback): $e');
      }
    }
  }

  Future<void> syncTopics({
    required AppPreferences prefs,
    bool subscribeAllUsers = false,
  }) async {
    if (!FirebaseBootstrap.isAvailable) return;
    await _ensureTopicLoaded();
    try {
      final messaging = FirebaseMessaging.instance;
      if (subscribeAllUsers) {
        await messaging.subscribeToTopic(topicAllUsers);
      }
      final nextTopic = stayModeTopic(prefs);
      final diff = computeTopicDiff(
        previousStayTopic: _lastStayTopic,
        nextStayTopic: nextTopic,
      );
      for (final oldTopic in diff.unsubscribe) {
        await messaging.unsubscribeFromTopic(oldTopic);
      }
      for (final newTopic in diff.subscribe) {
        await messaging.subscribeToTopic(newTopic);
      }
      _lastStayTopic = nextTopic;
      await _topicFile?.writeAsString(nextTopic ?? '', flush: true);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[FcmTopicService] syncTopics skipped: $e');
      }
    }
  }

  void dispose() {
    _fgSub?.cancel();
    _fgSub = null;
    _openSub?.cancel();
    _openSub = null;
  }
}
