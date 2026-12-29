import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    override func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        for urlContext in connectionOptions.urlContexts {
            WidgetBridge.shared.handleIncomingURL(urlContext.url)
        }
        super.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        var handled = false
        for urlContext in URLContexts {
            if WidgetBridge.shared.handleIncomingURL(urlContext.url) {
                handled = true
            }
        }
        if !handled {
            super.scene(scene, openURLContexts: URLContexts)
        }
    }
}
