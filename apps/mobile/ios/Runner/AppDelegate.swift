import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private let cuimsBridge = CuimsWebViewBridge()
    private let brightnessBridge = ScreenBrightnessBridge()

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        if let url = launchOptions?[.url] as? URL {
            WidgetBridge.shared.handleIncomingURL(url)
        }
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    override func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        if WidgetBridge.shared.handleIncomingURL(url) {
            return true
        }
        return super.application(app, open: url, options: options)
    }

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

        if let messenger = engineBridge.pluginRegistry
            .registrar(forPlugin: "UnifyNativeBridges")?
            .messenger() {
            cuimsBridge.register(with: messenger)
            brightnessBridge.register(with: messenger)
            WidgetBridge.shared.register(with: messenger)

            let systemChannel = FlutterMethodChannel(
                name: "com.cupulse.academics/system",
                binaryMessenger: messenger
            )
            systemChannel.setMethodCallHandler { call, result in
                if call.method == "getLocalTimezone" {
                    result(TimeZone.current.identifier)
                } else {
                    result(FlutterMethodNotImplemented)
                }
            }
        }
    }
}
