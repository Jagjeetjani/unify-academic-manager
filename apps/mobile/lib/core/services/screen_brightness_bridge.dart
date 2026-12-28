import 'package:flutter/services.dart';

/// Lightweight native Android screen brightness helper backed by
/// `MainActivity`'s `WindowManager.LayoutParams.screenBrightness`.
/// Safely no-ops on non-Android targets and widget tests.
class ScreenBrightnessBridge {
  const ScreenBrightnessBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.cupulse.academics/screen_brightness');

  /// Boosts current window brightness to maximum (`1.0`) and returns the prior
  /// value (`-1.0` when using system auto brightness), or `null` if unavailable.
  static Future<double?> setMaxBrightness() async {
    try {
      final res = await _channel.invokeMethod<num>('setMaxBrightness');
      return res?.toDouble();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Restores [previousValue] (passing `-1.0` resets to system auto brightness).
  static Future<void> restoreBrightness(double? previousValue) async {
    try {
      await _channel.invokeMethod<bool>(
        'restoreBrightness',
        {'value': previousValue ?? -1.0},
      );
    } on MissingPluginException {
      // No-op in tests / non-Android hosts.
    } on PlatformException {
      // Ignore transient window teardown errors.
    }
  }
}
