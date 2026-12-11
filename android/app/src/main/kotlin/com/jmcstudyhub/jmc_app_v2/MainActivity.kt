package com.jmcstudyhub.jmc_app_v2

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        SecureSessionStore.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        if (packageName.endsWith(".authenticated")) {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jmc/preview_legal")
                .setMethodCallHandler { call, result ->
                    if (call.method != "openTerms") {
                        result.notImplemented()
                    } else {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://jmcstudyhub.com/terms-of-service/")))
                            result.success(true)
                        } catch (_: ActivityNotFoundException) {
                            result.success(false)
                        }
                    }
                }
        }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "jmc/secure_vimeo",
            SecureVimeoViewFactory(this, flutterEngine.dartExecutor.binaryMessenger)
        )
        val markers = getSharedPreferences("mc-cp-003-catalogue", MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jmc/catalogue_storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "directory" -> result.success(
                        File(noBackupFilesDir, "mc-cp-003-catalogue").absolutePath
                    )
                    "guestDirectory" -> result.success(
                        File(noBackupFilesDir, "connected-guest-catalogue").absolutePath
                    )
                    "readInitializationMarker" -> result.success(
                        markers.getString("initialized", null)
                    )
                    "writeInitializationMarker" -> result.success(
                        markers.edit().putString("initialized", call.arguments as String).commit()
                    )
                    else -> result.notImplemented()
                }
            }
    }
}
