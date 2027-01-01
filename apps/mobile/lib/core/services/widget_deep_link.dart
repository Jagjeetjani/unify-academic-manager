/// Pure-Dart deep-link targets & URI parser for `unify://` widget actions.
enum WidgetDeepLinkTarget {
  messQr,
  messMenu,
  digitalId,
  timetable,
  datesheet,
  attendance,
  calendar,
  duo,
}

class WidgetDeepLink {
  const WidgetDeepLink._();

  static const String scheme = 'unify';

  /// Parses `unify://...` URIs emitted by iOS WidgetKit and Android AppWidgets.
  /// Returns `null` for unrecognized schemes or paths.
  static WidgetDeepLinkTarget? parse(String? rawUri) {
    final trimmed = rawUri?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.toLowerCase() != scheme) return null;

    var key = uri.host.trim().toLowerCase();
    if (key.isEmpty) {
      key = uri.pathSegments.isNotEmpty
          ? uri.pathSegments.first.trim().toLowerCase()
          : '';
    }
    return switch (key) {
      'mess-qr' || 'messqr' => WidgetDeepLinkTarget.messQr,
      'mess-menu' || 'messmenu' => WidgetDeepLinkTarget.messMenu,
      'digital-id' || 'digitalid' || 'profile' => WidgetDeepLinkTarget.digitalId,
      'timetable' => WidgetDeepLinkTarget.timetable,
      'datesheet' || 'exams' => WidgetDeepLinkTarget.datesheet,
      'attendance' => WidgetDeepLinkTarget.attendance,
      'calendar' => WidgetDeepLinkTarget.calendar,
      'duo' => WidgetDeepLinkTarget.duo,
      _ => null,
    };
  }

  /// Maps a [WidgetDeepLinkTarget] to its GoRouter location.
  /// Note: Digital ID is registered at `/profile` inside `router.dart`.
  static String routeFor(WidgetDeepLinkTarget target) => switch (target) {
        WidgetDeepLinkTarget.messQr => '/home',
        WidgetDeepLinkTarget.messMenu => '/home',
        WidgetDeepLinkTarget.digitalId => '/profile',
        WidgetDeepLinkTarget.timetable => '/timetable',
        WidgetDeepLinkTarget.datesheet => '/datesheet',
        WidgetDeepLinkTarget.attendance => '/attendance',
        WidgetDeepLinkTarget.calendar => '/calendar',
        WidgetDeepLinkTarget.duo => '/duo',
      };

  static bool opensTab(WidgetDeepLinkTarget target) => switch (target) {
        WidgetDeepLinkTarget.messQr ||
        WidgetDeepLinkTarget.messMenu ||
        WidgetDeepLinkTarget.timetable ||
        WidgetDeepLinkTarget.attendance =>
          true,
        WidgetDeepLinkTarget.digitalId ||
        WidgetDeepLinkTarget.datesheet ||
        WidgetDeepLinkTarget.calendar ||
        WidgetDeepLinkTarget.duo =>
          false,
      };
}
