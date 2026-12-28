package com.cupulse.academics

import android.view.WindowManager
import com.cupulse.academics.webview.CuimsWebViewBridge
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterFragmentActivity() {
    private var cuimsBridge: CuimsWebViewBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.cupulse.academics/system",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getLocalTimezone" -> {
                    val tzId = TimeZone.getDefault().id
                    result.success(if (tzId.isNullOrBlank()) "Asia/Kolkata" else tzId)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.cupulse.academics/screen_brightness",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setMaxBrightness" -> runOnUiThread {
                    val attrs = window.attributes
                    val previous = attrs.screenBrightness
                    attrs.screenBrightness = 1.0f
                    window.attributes = attrs
                    result.success(previous.toDouble())
                }
                "restoreBrightness" -> {
                    val target = (call.argument<Double>("value") ?: -1.0).toFloat()
                    runOnUiThread {
                        val attrs = window.attributes
                        attrs.screenBrightness = if (target < 0f) {
                            WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        } else {
                            target.coerceIn(0.01f, 1.0f)
                        }
                        window.attributes = attrs
                        result.success(true)
                    }
                }
                else -> result.notImplemented()
            }
        }

        val bridge = CuimsWebViewBridge(applicationContext)
        cuimsBridge = bridge
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CuimsWebViewBridge.CHANNEL,
        ).setMethodCallHandler(bridge)
    }

    override fun onDestroy() {
        cuimsBridge?.destroy()
        cuimsBridge = null
        super.onDestroy()
    }
}
