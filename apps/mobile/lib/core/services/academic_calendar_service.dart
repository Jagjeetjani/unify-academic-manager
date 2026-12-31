import 'dart:convert';
import 'package:flutter/services.dart';
import 'academic_calendar_engine.dart';

typedef CalendarAssetLoader = Future<String> Function(String assetPath);

/// Offline-first loader for `academic_calendar.json`:
/// prefers Remote Config (applied by `AppController`), then local cache JSON,
/// and finally the bundled `assets/academic_calendar.json` fallback.
class AcademicCalendarService {
  const AcademicCalendarService({CalendarAssetLoader? assetLoader})
      : _assetLoader = assetLoader;

  static const String bundledAssetPath = 'assets/academic_calendar.json';
  final CalendarAssetLoader? _assetLoader;

  static AcademicCalendar? tryParseCached(Map<String, dynamic>? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return null;
    try {
      final parsed = AcademicCalendar.fromJson(rawJson);
      return parsed.isValid ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  Future<AcademicCalendar?> loadBundled() async {
    try {
      final loader = _assetLoader ?? rootBundle.loadString;
      final raw = await loader(bundledAssetPath);
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final parsed = AcademicCalendar.fromJson(
          Map<String, dynamic>.from(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          ),
        );
        return parsed.isValid ? parsed : null;
      }
    } catch (_) {}
    return null;
  }
}
