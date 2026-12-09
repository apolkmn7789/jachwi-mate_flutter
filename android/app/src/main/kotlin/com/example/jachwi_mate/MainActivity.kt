package com.example.jachwi_mate

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jachwimate/app")
            .setMethodCallHandler { call, result ->
                if (call.method == "applicationId") result.success(packageName)
                else result.notImplemented()
            }
    }
}
