package com.cupulse.academics

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import com.cupulse.academics.webview.CuimsWebViewBridge
import com.cupulse.academics.widget.UnifyWidgetData
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterFragmentActivity() {
    private var cuimsBridge: CuimsWebViewBridge? = null
    private var widgetChannel: MethodChannel? = null
    private var pendingDeepLink: String? = null

    private fun extractUnifyDeepLink(intent: Intent?): String? {
        if (intent == null) return null
        val fromData = intent.data?.toString()
        if (!fromData.isNullOrBlank() && fromData.startsWith("unify://", ignoreCase = true)) {
            return fromData
        }
        val fromExtra = intent.getStringExtra(UnifyWidgetData.EXTRA_DEEP_LINK)
        if (!fromExtra.isNullOrBlank() && fromExtra.startsWith("unify://", ignoreCase = true)) {
            return fromExtra
        }
        return null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        extractUnifyDeepLink(intent)?.let { pendingDeepLink = it }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractUnifyDeepLink(intent) ?: return
        val channel = widgetChannel
        if (channel != null) {
            channel.invokeMethod("onDeepLink", link)
        } else {
            pendingDeepLink = link
        }
    }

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

        val wChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.cupulse.academics/widget_bridge",
        )
        widgetChannel = wChannel
        wChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "saveSnapshot" -> {
                    val json = call.argument<String>("json") ?: ""
                    UnifyWidgetData.saveSnapshot(applicationContext, json)
                    result.success(true)
                }
                "clearSnapshot" -> {
                    val signedOut = call.argument<String>("signedOutJson")
                        ?: """{"schemaVersion":1,"signedIn":false}"""
                    UnifyWidgetData.clearSnapshot(applicationContext, signedOut)
                    result.success(true)
                }
                "reloadWidgets" -> {
                    UnifyWidgetData.updateAllWidgets(applicationContext)
                    result.success(true)
                }
                "getInitialDeepLink" -> {
                    val value = pendingDeepLink
                    pendingDeepLink = null
                    result.success(value)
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
        widgetChannel = null
        cuimsBridge?.destroy()
        cuimsBridge = null
        super.onDestroy()
    }
}
