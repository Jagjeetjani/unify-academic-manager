import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../features/campus/datesheet_helpers.dart';
import 'smart_alert_engine.dart';

/// Formatted exam reminder title/body produced deterministically from Date Sheet
/// + silent `Important Message` room matching.
class ExamReminderContent {
  const ExamReminderContent({
    required this.title,
    required this.body,
    required this.roomLabel,
    required this.roomConfirmed,
  });

  final String title;
  final String body;
  final String roomLabel;
  final bool roomConfirmed;
}

/// Pure-Dart scheduled exam reminder specification for testing and scheduling.
class ExamReminderSpec {
  const ExamReminderSpec({
    required this.id,
    required this.scheduledAt,
    required this.title,
    required this.body,
    required this.payload,
  });

  final int id;
  final DateTime scheduledAt;
  final String title;
  final String body;
  final String payload;
}

/// Manages local delta-change alerts, smart diff alerts, deep links, and
/// upcoming class / exam / homework reminders.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const MethodChannel _systemChannel =
      MethodChannel('com.cupulse.academics/system');

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  void Function(String route)? _routeHandler;
  String? _pendingLaunchRoute;

  void _log(String msg, Object err) {
    if (kDebugMode) {
      debugPrint('[NotificationService] $msg: $err');
    }
  }

  /// Resolves a notification payload token into an app GoRouter route.
  static String? resolveRouteFromPayload(String? payload) {
    final p = payload?.trim() ?? '';
    if (p.isEmpty) return null;
    if (p == 'route:academics_marks') return '/academics?tab=marks';
    if (p == 'route:academics_results') return '/academics?tab=results';
    if (p == 'route:attendance') return '/attendance';
    if (p == 'route:datesheet' || p.startsWith('exam:')) return '/datesheet';
    if (p == 'route:notices') return '/notices';
    if (p == 'route:fees') return '/fees';
    if (p == 'route:timetable' || p.startsWith('class:')) return '/timetable';
    if (p == 'route:planner' || p.startsWith('task:')) return '/planner';
    if (p == 'route:contacts') return '/contacts';
    if (p == 'route:duo' || p == 'duo') return '/duo';
    if (p.startsWith('route:/')) return p.substring('route:'.length);
    return null;
  }

  /// Registers the active navigation handler and flushes any cold-launch tap route.
  void setNotificationRouteHandler(void Function(String route)? handler) {
    _routeHandler = handler;
    if (handler != null && _pendingLaunchRoute != null) {
      final route = _pendingLaunchRoute!;
      _pendingLaunchRoute = null;
      handler(route);
    }
  }

  void _dispatchPayload(String? payload) {
    final route = resolveRouteFromPayload(payload);
    if (route == null) return;
    final handler = _routeHandler;
    if (handler != null) {
      handler(route);
    } else {
      _pendingLaunchRoute = route;
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      tz_data.initializeTimeZones();
      var tzName = 'Asia/Kolkata';
      try {
        final nativeTz =
            await _systemChannel.invokeMethod<String>('getLocalTimezone');
        if (nativeTz != null && nativeTz.trim().isNotEmpty) {
          tzName = nativeTz.trim();
        }
      } catch (e) {
        _log('Timezone channel unavailable, defaulting to Asia/Kolkata', e);
      }
      try {
        tz.setLocalLocation(tz.getLocation(tzName));
      } catch (e) {
        _log('Unknown timezone "$tzName", falling back to Asia/Kolkata', e);
        tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
      }

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      // Defer iOS permission prompt until explicit user opt-in (never at cold boot).
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _plugin.initialize(
        const InitializationSettings(android: androidInit, iOS: darwinInit),
        onDidReceiveNotificationResponse: (response) {
          _dispatchPayload(response.payload);
        },
      );

      // Register dedicated Android notification channels alongside existing IDs.
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl != null) {
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            SmartAlertChannel.academicAlerts,
            'Academic Alerts',
            description: 'New marks, semester results, and attendance warnings',
            importance: Importance.high,
          ),
        );
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            SmartAlertChannel.examReminders,
            'Exam Reminders',
            description:
                'Evening-before and 1-hour-before reminders for upcoming exams',
            importance: Importance.high,
          ),
        );
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            SmartAlertChannel.campusUpdates,
            'Campus Updates',
            description: 'New campus notices and pending fee due alerts',
            importance: Importance.defaultImportance,
          ),
        );
      }

      // Capture cold-launch notification tap so router opens the target screen post-boot.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        _dispatchPayload(launch?.notificationResponse?.payload);
      }

      _initialized = true;
    } catch (e) {
      _log('initialize failed', e);
    }
  }

  Future<bool> requestPermission() async {
    try {
      if (!kIsWeb && Platform.isIOS) {
        final iosImpl = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final granted = await iosImpl?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidImpl?.requestNotificationsPermission();
      return granted ?? true;
    } catch (e) {
      _log('requestPermission failed', e);
      return false;
    }
  }

  /// Safe pending notification ceiling on iOS (Apple hard cap is 64).
  static const int iosPendingNotificationBudget = 60;

  /// Cancels scheduled class (`2000..49999`), exam (`50000..99999`), and
  /// optionally planner task (`>= 100000`) reminders.
  Future<void> cancelAllReminders({bool includeTasks = false}) async {
    if (!_initialized) return;
    try {
      final pending = await _plugin.pendingNotificationRequests();
      for (final req in pending) {
        final isClassOrExam = req.id >= 2000 && req.id < 100000;
        final isTask = req.id >= 100000;
        if (isClassOrExam || (includeTasks && isTask)) {
          await _plugin.cancel(req.id);
        }
      }
    } catch (e) {
      _log('cancelAllReminders failed', e);
    }
  }

  /// Schedules exam reminders first (highest priority, nearest first) and then
  /// repeating class reminders within iOS's 60-notification budget.
  Future<void> syncAllReminders({
    required List<TimetableSlot> timetable,
    required List<ExamScheduleEntry> dateSheet,
    required List<String> importantMessages,
    required int minutesBefore,
    required bool enabled,
    bool examRemindersEnabled = true,
  }) async {
    await scheduleExamReminders(
      dateSheet: dateSheet,
      importantMessages: importantMessages,
      enabled: examRemindersEnabled,
    );
    await scheduleNextClassReminders(
      timetable: timetable,
      minutesBefore: minutesBefore,
      enabled: enabled,
    );
  }

  Future<void> showDeltaAlerts(List<ChangeAlert> alerts) async {
    if (!_initialized || alerts.isEmpty) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'cupulse_deltas',
        'Academic Updates',
        channelDescription: 'Attendance, marks, timetable, and notice changes',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
      iOS: DarwinNotificationDetails(),
    );
    final summary = alerts.length == 1
        ? alerts.first.body
        : '${alerts.length} new updates detected since last sync.';
    final title = alerts.length == 1
        ? alerts.first.title
        : 'Unify • Academic Updates';
    try {
      await _plugin.show(1001, title, summary, details, payload: 'route:notices');
    } catch (e) {
      _log('showDeltaAlerts failed', e);
    }
  }

  /// Displays a foreground FCM broadcast message using the Campus Updates channel.
  Future<void> showRemoteBroadcast({
    required String title,
    required String body,
    String? route,
  }) async {
    if (!_initialized || body.trim().isEmpty) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        SmartAlertChannel.campusUpdates,
        'Campus Updates',
        channelDescription: 'New campus notices and campus broadcast alerts',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );
    final payload = (route != null && route.startsWith('/'))
        ? 'route:$route'
        : 'route:/notices';
    try {
      final id = 9000 + (DateTime.now().millisecondsSinceEpoch % 500);
      await _plugin.show(id, title, body, details, payload: payload);
    } catch (e) {
      _log('showRemoteBroadcast failed', e);
    }
  }

  /// Displays a subtle notification for a fresh incoming Duo Campus Ping.
  Future<void> showDuoPing({
    required String partnerName,
    required String emoji,
    required String label,
  }) async {
    if (!_initialized) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        SmartAlertChannel.campusUpdates,
        'Campus Updates',
        channelDescription: 'New campus notices and Duo ping alerts',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );
    try {
      final id = 9600 + (DateTime.now().millisecondsSinceEpoch % 200);
      await _plugin.show(
        id,
        'Ping from $partnerName',
        '$emoji $label',
        details,
        payload: 'route:duo',
      );
    } catch (e) {
      _log('showDuoPing failed', e);
    }
  }

  /// Shows strictly deduplicated smart diff alerts on dedicated channels with
  /// structured tap-to-navigate payloads.
  Future<void> showSmartAlerts(List<SmartAlertItem> alerts) async {
    if (!_initialized || alerts.isEmpty) return;
    for (final alert in alerts) {
      final isCampus = alert.channelId == SmartAlertChannel.campusUpdates;
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          alert.channelId,
          isCampus ? 'Campus Updates' : 'Academic Alerts',
          channelDescription: isCampus
              ? 'New campus notices and pending fee due alerts'
              : 'New marks, semester results, and attendance warnings',
          importance:
              isCampus ? Importance.defaultImportance : Importance.high,
          priority: isCampus ? Priority.defaultPriority : Priority.high,
        ),
        iOS: const DarwinNotificationDetails(),
      );
      try {
        await _plugin.show(
          alert.id,
          alert.title,
          alert.body,
          details,
          payload: alert.payload,
        );
      } catch (e) {
        _log('showSmartAlerts failed for id=${alert.id}', e);
      }
    }
  }

  Future<void> scheduleNextClassReminders({
    required List<TimetableSlot> timetable,
    required int minutesBefore,
    required bool enabled,
  }) async {
    if (!_initialized) return;
    try {
      final pending = await _plugin.pendingNotificationRequests();
      var reservedCount = 0;
      for (final req in pending) {
        if (req.id >= 2000 && req.id < 50000) {
          await _plugin.cancel(req.id);
        } else if (req.id >= 50000) {
          reservedCount++;
        }
      }
      if (!enabled || minutesBefore <= 0 || timetable.isEmpty) return;
      final isIos = !kIsWeb && Platform.isIOS;
      final classBudget = isIos
          ? (iosPendingNotificationBudget - reservedCount)
              .clamp(0, iosPendingNotificationBudget)
          : 48000;
      if (classBudget <= 0) return;

      const dayMap = {
        'Mon': DateTime.monday,
        'Tue': DateTime.tuesday,
        'Wed': DateTime.wednesday,
        'Thu': DateTime.thursday,
        'Fri': DateTime.friday,
        'Sat': DateTime.saturday,
        'Sun': DateTime.sunday,
      };
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'cupulse_classes',
          'Class Reminders',
          channelDescription: 'Reminders before your upcoming lectures and labs',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );

      final now = tz.TZDateTime.now(tz.local);
      final candidates = <(tz.TZDateTime when, TimetableSlot slot)>[];
      for (final slot in timetable) {
        final targetWd = dayMap[slot.dayOfWeek];
        if (targetWd == null) continue;
        final daysAhead = (targetWd - now.weekday + 7) % 7;
        final parts = slot.startTime.split(':');
        final hour = int.tryParse(parts[0]) ?? 9;
        final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 30 : 30;
        var scheduled = tz.TZDateTime(
          tz.local,
          now.year,
          now.month,
          now.day + daysAhead,
          hour,
          minute,
        ).subtract(Duration(minutes: minutesBefore));
        if (scheduled.isBefore(now)) {
          scheduled = scheduled.add(const Duration(days: 7));
        }
        candidates.add((scheduled, slot));
      }
      candidates.sort((a, b) => a.$1.compareTo(b.$1));

      var id = 2000;
      var scheduledCount = 0;
      for (final (scheduled, slot) in candidates) {
        if (id >= 50000 || scheduledCount >= classBudget) break;
        await _plugin.zonedSchedule(
          id++,
          '${slot.subjectName} in $minutesBefore min',
          '${slot.sessionTypeLabel} • Room ${slot.room.isEmpty ? "TBA" : slot.room}',
          scheduled,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: 'route:timetable',
        );
        scheduledCount++;
      }
    } catch (e) {
      _log('scheduleNextClassReminders failed', e);
    }
  }

  /// Pure-Dart formatter for exam reminders so UI, notifications, and unit tests
  /// share exact stage, Block, Slot, and `Room: TBA` / confirmed room text.
  static ExamReminderContent formatExamReminderContent({
    required ExamScheduleEntry exam,
    required ExamRoomMatch? roomMatch,
    required String leadLabel,
  }) {
    final stageBadge = parseExamStageBadge(exam.category);
    final stagePrefix =
        stageBadge.stage.isNotEmpty ? '${stageBadge.stage} · ' : '';
    final qualSuffix =
        stageBadge.qualifier.isNotEmpty ? ' (${stageBadge.qualifier})' : '';
    final titleName = formatExamTitleCase(exam.subjectName);
    final roomConfirmed =
        roomMatch != null && roomMatch.roomChipLabel.isNotEmpty;
    final roomLabel = examRoomDisplayLabel(roomMatch, isCompleted: false);
    final blockLabel = (roomMatch != null && roomMatch.block.isNotEmpty)
        ? roomMatch.block
        : formatExamBlock(exam.room);
    final slotLabel = examSlotLabel(exam.seatNo);
    final details = [
      if (blockLabel.isNotEmpty) blockLabel,
      if (slotLabel.isNotEmpty) slotLabel,
      if (roomLabel.isNotEmpty) roomLabel,
      formatExamTime12Hour(exam.timeSlot),
    ].join(' · ');

    return ExamReminderContent(
      title: '$stagePrefix$titleName$qualSuffix ($leadLabel)',
      body: details,
      roomLabel: roomLabel,
      roomConfirmed: roomConfirmed,
    );
  }

  /// Deterministic exam reminder ID mapped into `[50000, 99999]`.
  static int examReminderId(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return 50000 + (hash % 50000);
  }

  /// Computes deterministic evening-before (20:00) and 60-min-before exam
  /// reminders for every upcoming exam in [dateSheet], skipping past events.
  static List<ExamReminderSpec> computeExamReminderSpecs({
    required List<ExamScheduleEntry> dateSheet,
    required List<String> importantMessages,
    required DateTime now,
    int maxCount = 50000,
  }) {
    if (dateSheet.isEmpty || maxCount <= 0) return const [];
    final roomMatches = matchExamRooms(dateSheet, importantMessages);
    final specs = <ExamReminderSpec>[];
    final usedIds = <int>{};

    int uniqueId(String key) {
      var id = examReminderId(key);
      while (usedIds.contains(id)) {
        id = 50000 + ((id - 50000 + 1) % 50000);
      }
      usedIds.add(id);
      return id;
    }

    for (final exam in dateSheet) {
      final start = parseExamStartDateTime(exam);
      if (start == null || !start.isAfter(now)) continue;

      final matched = roomMatches[examMatchKey(exam)];
      final titleName = formatExamTitleCase(exam.subjectName);
      final roomLabel = examRoomDisplayLabel(matched, isCompleted: false);
      final blockLabel = (matched != null && matched.block.isNotEmpty)
          ? matched.block
          : formatExamBlock(exam.room);
      final slotLabel = examSlotLabel(exam.seatNo);
      final timeLabel = formatExamTime12Hour(exam.timeSlot);
      final body = [
        titleName,
        if (blockLabel.isNotEmpty) blockLabel,
        if (slotLabel.isNotEmpty) slotLabel,
        if (roomLabel.isNotEmpty && roomLabel != 'Room: TBA') roomLabel,
      ].join(' · ');

      final eveAt = DateTime(start.year, start.month, start.day - 1, 20, 0);
      if (eveAt.isAfter(now)) {
        specs.add(ExamReminderSpec(
          id: uniqueId('${exam.subjectCode}|${exam.date}|${exam.timeSlot}|eve'),
          scheduledAt: eveAt,
          title: 'Exam tomorrow · $timeLabel',
          body: body,
          payload: 'route:datesheet',
        ));
      }

      final hourBeforeAt = start.subtract(const Duration(minutes: 60));
      if (hourBeforeAt.isAfter(now)) {
        specs.add(ExamReminderSpec(
          id: uniqueId('${exam.subjectCode}|${exam.date}|${exam.timeSlot}|1h'),
          scheduledAt: hourBeforeAt,
          title: 'Exam in 1 hour',
          body: body,
          payload: 'route:datesheet',
        ));
      }
    }

    specs.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    return specs.take(maxCount).toList();
  }

  /// Schedules/refreshes local exam reminders (IDs 50000..99999) using
  /// evening-before 20:00 and 60-min-before alerts with deterministic IDs.
  Future<void> scheduleExamReminders({
    required List<ExamScheduleEntry> dateSheet,
    required List<String> importantMessages,
    required bool enabled,
  }) async {
    if (!_initialized) return;
    try {
      final pending = await _plugin.pendingNotificationRequests();
      var reservedCount = 0;
      for (final req in pending) {
        if (req.id >= 50000 && req.id < 100000) {
          await _plugin.cancel(req.id);
        } else if (req.id >= 100000) {
          reservedCount++;
        }
      }
      if (!enabled || dateSheet.isEmpty) return;

      final isIos = !kIsWeb && Platform.isIOS;
      final examBudget = isIos
          ? (iosPendingNotificationBudget - reservedCount)
              .clamp(0, iosPendingNotificationBudget)
          : 50000;
      if (examBudget <= 0) return;

      final now = tz.TZDateTime.now(tz.local);
      final specs = computeExamReminderSpecs(
        dateSheet: dateSheet,
        importantMessages: importantMessages,
        now: DateTime(now.year, now.month, now.day, now.hour, now.minute, now.second),
        maxCount: examBudget,
      );

      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          SmartAlertChannel.examReminders,
          'Exam Reminders',
          channelDescription:
              'Evening-before and 1-hour-before reminders for upcoming exams',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );

      for (final spec in specs) {
        final scheduled = tz.TZDateTime(
          tz.local,
          spec.scheduledAt.year,
          spec.scheduledAt.month,
          spec.scheduledAt.day,
          spec.scheduledAt.hour,
          spec.scheduledAt.minute,
        );
        await _plugin.zonedSchedule(
          spec.id,
          spec.title,
          spec.body,
          scheduled,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: spec.payload,
        );
      }
    } catch (e) {
      _log('scheduleExamReminders failed', e);
    }
  }

  /// Deterministic 31-bit FNV-1a notification ID mapped into [100000, 2100000000).
  static int taskBaseNotificationId(String taskId) {
    var hash = 0x811c9dc5;
    for (final unit in taskId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return 100000 + (hash % 2000000000);
  }

  Future<int> _resolveTaskNotificationId(String taskId) async {
    final payload = 'route:planner:$taskId';
    final pending = await _plugin.pendingNotificationRequests();
    for (final req in pending) {
      if (req.payload == payload || req.payload == 'task:$taskId') {
        return req.id;
      }
    }
    final used = pending.map((r) => r.id).toSet();
    var candidate = taskBaseNotificationId(taskId);
    while (used.contains(candidate)) {
      candidate = 100000 + ((candidate - 100000 + 1) % 2000000000);
    }
    return candidate;
  }

  Future<void> cancelTaskReminder(String taskId) async {
    if (!_initialized) return;
    try {
      final pending = await _plugin.pendingNotificationRequests();
      for (final req in pending) {
        if (req.payload == 'task:$taskId' ||
            req.payload == 'route:planner:$taskId') {
          await _plugin.cancel(req.id);
        }
      }
    } catch (e) {
      _log('cancelTaskReminder failed', e);
    }
  }

  Future<void> scheduleTaskReminder(PlannerTask task) async {
    if (!_initialized) return;
    try {
      if (task.isCompleted || task.dueDateIso == null) {
        await cancelTaskReminder(task.id);
        return;
      }
      final parsed = DateTime.tryParse(task.dueDateIso!);
      if (parsed == null) return;
      final scheduled = tz.TZDateTime(
        tz.local,
        parsed.year,
        parsed.month,
        parsed.day,
        9,
        0,
      );
      if (scheduled.isBefore(tz.TZDateTime.now(tz.local))) {
        await cancelTaskReminder(task.id);
        return;
      }
      final id = await _resolveTaskNotificationId(task.id);
      await _plugin.zonedSchedule(
        id,
        'Due today: ${task.title}',
        '${task.kind}${task.subjectCode.isNotEmpty ? " • ${task.subjectCode}" : ""}',
        scheduled,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'cupulse_planner',
            'Homework & Deadlines',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'route:planner:${task.id}',
      );
    } catch (e) {
      _log('scheduleTaskReminder failed', e);
    }
  }
}
