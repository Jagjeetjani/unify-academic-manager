import Flutter
import UIKit

/// Lightweight iOS screen brightness bridge matching Android's
/// `com.cupulse.academics/screen_brightness` MethodChannel.
final class ScreenBrightnessBridge {
    static let channelName = "com.cupulse.academics/screen_brightness"
    private var savedBrightness: CGFloat?

    func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(nil)
                return
            }
            switch call.method {
            case "setMaxBrightness":
                DispatchQueue.main.async {
                    let prev = UIScreen.main.brightness
                    if self.savedBrightness == nil {
                        self.savedBrightness = prev
                    }
                    UIScreen.main.brightness = 1.0
                    result(Double(prev))
                }
            case "restoreBrightness":
                let args = call.arguments as? [String: Any]
                let rawVal = (args?["value"] as? NSNumber)?.doubleValue ?? -1.0
                DispatchQueue.main.async {
                    if rawVal >= 0.0 && rawVal <= 1.0 {
                        UIScreen.main.brightness = CGFloat(rawVal)
                    } else if let prev = self.savedBrightness {
                        UIScreen.main.brightness = prev
                    }
                    self.savedBrightness = nil
                    result(true)
                }
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }
}
