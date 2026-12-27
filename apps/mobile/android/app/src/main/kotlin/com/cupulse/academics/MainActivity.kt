package com.cupulse.academics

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
