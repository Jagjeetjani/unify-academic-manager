import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Manages local delta-change alerts and upcoming class / homework reminders.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      tz_data.initializeTimeZones();
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings();
      await _plugin.initialize(
        const InitializationSettings(android: androidInit, iOS: darwinInit),
      );
      _initialized = true;
    } catch (_) {
      // Safe no-op in headless/test runs.
    }
  }

  Future<void> requestPermission() async {
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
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
        : 'CU Pulse • Academic Updates';
    try {
      await _plugin.show(1001, title, summary, details);
    } catch (_) {}
  }

  Future<void> scheduleNextClassReminders({
    required List<TimetableSlot> timetable,
    required int minutesBefore,
    required bool enabled,
  }) async {
    if (!_initialized) return;
    try {
      // Cancel previously scheduled class reminders (IDs 2000..2099)
      for (var id = 2000; id < 2060; id++) {
        await _plugin.cancel(id);
      }
      if (!enabled || timetable.isEmpty) return;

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
      var id = 2000;
      for (final slot in timetable) {
        if (id >= 2060) break;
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
        await _plugin.zonedSchedule(
          id++,
          '${slot.subjectName} in $minutesBefore min',
          '${slot.sessionTypeLabel} • Room ${slot.room.isEmpty ? "TBA" : slot.room}',
          scheduled,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        );
      }
    } catch (_) {}
  }

  Future<void> scheduleTaskReminder(PlannerTask task) async {
    if (!_initialized || task.dueDateIso == null) return;
    try {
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
      if (scheduled.isBefore(tz.TZDateTime.now(tz.local))) return;
      await _plugin.zonedSchedule(
        3000 + (task.id.hashCode.abs() % 900),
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
      );
    } catch (_) {}
  }
}
