package com.cupulse.academics

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterFragmentActivity() {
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
    }
}
