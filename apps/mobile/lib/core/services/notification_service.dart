import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../features/campus/datesheet_helpers.dart';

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

/// Manages local delta-change alerts and upcoming class / exam / homework reminders.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const MethodChannel _systemChannel =
      MethodChannel('com.cupulse.academics/system');

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  void _log(String msg, Object err) {
    if (kDebugMode) {
      debugPrint('[NotificationService] $msg: $err');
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
      );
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
  /// repeating class reminders within iOS's 60-notification budget so Apple's
  /// 64-pending cap never silently drops exam or task alerts.
  Future<void> syncAllReminders({
    required List<TimetableSlot> timetable,
    required List<ExamScheduleEntry> dateSheet,
    required List<String> importantMessages,
    required int minutesBefore,
    required bool enabled,
  }) async {
    await scheduleExamReminders(
      dateSheet: dateSheet,
      importantMessages: importantMessages,
      enabled: enabled,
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
      await _plugin.show(1001, title, summary, details);
    } catch (e) {
      _log('showDeltaAlerts failed', e);
    }
  }

  Future<void> scheduleNextClassReminders({
    required List<TimetableSlot> timetable,
    required int minutesBefore,
    required bool enabled,
  }) async {
    if (!_initialized) return;
    try {
      // Cancel all previously scheduled class reminders (IDs 2000..49999)
      // keeping exam reminders (50000..99999) and tasks (>= 100000) separate.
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
          ? (iosPendingNotificationBudget - reservedCount).clamp(0, iosPendingNotificationBudget)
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
          payload: 'class:${slot.dayOfWeek}:${slot.subjectCode}:${slot.startTime}',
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
    final qualSuffix = stageBadge.qualifier.isNotEmpty
        ? ' (${stageBadge.qualifier})'
        : '';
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

  /// Schedules/refreshes local exam reminders (IDs 50000..99999) using the
  /// silent multi-signal room matcher so confirmed rooms replace `Room: TBA`
  /// automatically whenever `Important Message` notices update.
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
          ? (iosPendingNotificationBudget - reservedCount).clamp(0, iosPendingNotificationBudget)
          : 50000;
      if (examBudget <= 0) return;

      final roomMatches = matchExamRooms(dateSheet, importantMessages);
      final now = tz.TZDateTime.now(tz.local);
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'cupulse_exams',
          'Exam Reminders',
          channelDescription:
              'Upcoming exam alerts with stage, block, slot, and room updates',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      );

      final events = <(tz.TZDateTime scheduled, ExamScheduleEntry exam, ExamRoomMatch? matched, String leadLabel)>[];
      for (final exam in dateSheet) {
        final start = parseExamStartDateTime(exam);
        if (start == null) continue;
        final examTz = tz.TZDateTime(
          tz.local,
          start.year,
          start.month,
          start.day,
          start.hour,
          start.minute,
        );
        if (!examTz.isAfter(now)) continue;

        final matched = roomMatches[examMatchKey(exam)];
        const leads = <(Duration, String)>[
          (Duration(hours: 24), 'tomorrow'),
          (Duration(hours: 2), 'in 2h'),
        ];
        for (final (lead, leadLabel) in leads) {
          final scheduled = examTz.subtract(lead);
          if (!scheduled.isAfter(now)) continue;
          events.add((scheduled, exam, matched, leadLabel));
        }
      }
      // Prioritize nearest upcoming exam alerts first under iOS's 60-notification budget.
      events.sort((a, b) => a.$1.compareTo(b.$1));

      var id = 50000;
      var scheduledCount = 0;
      for (final (scheduled, exam, matched, leadLabel) in events) {
        if (id >= 100000 || scheduledCount >= examBudget) break;
        final msg = formatExamReminderContent(
          exam: exam,
          roomMatch: matched,
          leadLabel: leadLabel,
        );
        await _plugin.zonedSchedule(
          id++,
          msg.title,
          msg.body,
          scheduled,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'exam:${exam.subjectCode}:$leadLabel',
        );
        scheduledCount++;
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
    final payload = 'task:$taskId';
    final pending = await _plugin.pendingNotificationRequests();
    for (final req in pending) {
      if (req.payload == payload) return req.id;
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
      final payload = 'task:$taskId';
      final pending = await _plugin.pendingNotificationRequests();
      for (final req in pending) {
        if (req.payload == payload) {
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
        payload: 'task:${task.id}',
      );
    } catch (e) {
      _log('scheduleTaskReminder failed', e);
    }
  }
}
