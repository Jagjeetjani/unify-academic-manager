import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:portal_engine/portal_engine.dart';

/// Synchronizes weekly timetable slots into Android HomeWidgetPreferences so the
/// native home-screen widget stays accurate offline.
class WidgetSyncService {
  const WidgetSyncService._();

  static const String androidWidgetName = 'widget.CuPulseTimetableWidget';
  static const String timetableKey = 'timetable_data';

  static Future<void> pushTimetable(List<TimetableSlot> slots) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final grouped = <String, List<Map<String, dynamic>>>{};
      for (final s in slots) {
        grouped.putIfAbsent(s.dayOfWeek, () => []).add(s.toWidgetJson());
      }
      for (final list in grouped.values) {
        list.sort(
          (a, b) => (a['time'] as String).compareTo(b['time'] as String),
        );
      }
      await HomeWidget.saveWidgetData<String>(timetableKey, jsonEncode(grouped));
      await HomeWidget.updateWidget(androidName: androidWidgetName);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[WidgetSyncService] pushTimetable skipped: $e');
      }
    }
  }
}
