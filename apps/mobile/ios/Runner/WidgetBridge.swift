import Flutter
import Foundation
import UIKit
import WidgetKit

/// Bridges Flutter widget snapshots & `unify://` deep links to iOS WidgetKit.
final class WidgetBridge {
    static let shared = WidgetBridge()

    static let channelName = "com.cupulse.academics/widget_bridge"
    static let appGroupId = "group.com.cupulse.cuPulse"
    static let snapshotKey = "unify_widget_snapshot_v1"
    static let legacyTimetableKey = "timetable_data"
    static let snapshotFileName = "unify_widget_snapshot_v1.json"

    private var channel: FlutterMethodChannel?
    private var pendingDeepLink: String?

    private init() {}

    func register(with messenger: FlutterBinaryMessenger) {
        let methodChannel = FlutterMethodChannel(
            name: WidgetBridge.channelName,
            binaryMessenger: messenger
        )
        channel = methodChannel
        methodChannel.setMethodCallHandler { [weak self] call, result in
            guard let self = self else {
                result(nil)
                return
            }
            switch call.method {
            case "saveSnapshot":
                let args = call.arguments as? [String: Any]
                let json = args?["json"] as? String ?? ""
                self.persistSnapshot(json: json, clearLegacy: false)
                result(true)
            case "clearSnapshot":
                let args = call.arguments as? [String: Any]
                let signedOut = args?["signedOutJson"] as? String
                    ?? "{\"schemaVersion\":1,\"signedIn\":false}"
                self.persistSnapshot(json: signedOut, clearLegacy: true)
                result(true)
            case "reloadWidgets":
                self.reloadAllTimelines()
                result(true)
            case "getInitialDeepLink":
                let value = self.pendingDeepLink
                self.pendingDeepLink = nil
                result(value)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    @discardableResult
    func handleIncomingURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "unify" else {
            return false
        }
        let uriString = url.absoluteString
        if let activeChannel = channel {
            DispatchQueue.main.async {
                activeChannel.invokeMethod("onDeepLink", arguments: uriString)
            }
        } else {
            pendingDeepLink = uriString
        }
        return true
    }

    private func persistSnapshot(json: String, clearLegacy: Bool) {
        if let sharedDefaults = UserDefaults(suiteName: WidgetBridge.appGroupId) {
            if clearLegacy {
                sharedDefaults.removeObject(forKey: WidgetBridge.legacyTimetableKey)
            }
            sharedDefaults.set(json, forKey: WidgetBridge.snapshotKey)
            sharedDefaults.synchronize()
        }

        // Also mirror to standard UserDefaults as a host-app safety fallback.
        if clearLegacy {
            UserDefaults.standard.removeObject(forKey: WidgetBridge.legacyTimetableKey)
        }
        UserDefaults.standard.set(json, forKey: WidgetBridge.snapshotKey)

        // Fallback shared container file for resilience across iOS restarts.
        if let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: WidgetBridge.appGroupId
        ) {
            let fileURL = containerURL.appendingPathComponent(WidgetBridge.snapshotFileName)
            try? json.data(using: .utf8)?.write(to: fileURL, options: [.atomic])
        }

        reloadAllTimelines()
    }

    private func reloadAllTimelines() {
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
