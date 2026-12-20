package com.jmcstudyhub.jmc_app_v2

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.URI

class MainActivity : FlutterActivity() {
    private var googleCredentials: GoogleCredentialBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Flutter paints the complete brand on its own initialization screen.
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        googleCredentials?.onWindowFocusChanged(hasFocus)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (packageName != richPilotPackage || !intent.hasExtra(videoPilotExtra)) return
        val wasArmed = isProductionVideoPilotArmed()
        setIntent(intent)
        // Flutter reads arming at startup. Restart its activity for an explicit change.
        if (wasArmed != isProductionVideoPilotArmed()) recreate()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (packageName == "com.jmcstudyhub.jmc_app_v2.local" ||
            packageName == "com.jmcstudyhub.jmc_app_v2.authenticated" ||
            packageName == richPilotPackage
        ) {
            googleCredentials = GoogleCredentialBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        }
        if (packageName == richPilotPackage) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jmc/video_pilot")
                .setMethodCallHandler { call, result ->
                    if (call.method == "isArmed") {
                        val armed = isProductionVideoPilotArmed()
                        Log.i("JMC_VIMEO_PILOT", "armed=$armed")
                        result.success(armed)
                    } else {
                        result.notImplemented()
                    }
                }
        }
        SecureSessionStore.register(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jmc/public_links")
            .setMethodCallHandler { call, result ->
                if (call.method != "openHttps") {
                    result.notImplemented()
                } else {
                    result.success(openPublicLink(call.arguments as? String))
                }
            }
        // Keep public links restricted. Local consent can open only the
        // approved LocalWP origin in an external browser, with no headers.
        if (packageName == "com.jmcstudyhub.jmc_app_v2.local") {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "jmc/local_legal")
                .setMethodCallHandler { call, result ->
                    if (call.method != "openLegal") {
                        result.notImplemented()
                    } else {
                        val uri = (call.arguments as? String)?.let { runCatching { URI(it) }.getOrNull() }
                        result.success(uri != null && uri.scheme == "https" &&
                            uri.host == "jmc-dev.local" && uri.port in listOf(-1, 443) &&
                            uri.rawUserInfo == null && uri.rawPath.length > 1 && openInBrowser(uri))
                    }
                }
        }
        if (packageName.endsWith(".authenticated") || packageName == richPilotPackage) {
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
                    "articleDirectory" -> result.success(
                        File(cacheDir, "public-articles").absolutePath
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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        googleCredentials?.close()
        googleCredentials = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun openPublicLink(value: String?): Boolean {
        val uri = value?.let { runCatching { URI(it) }.getOrNull() } ?: return false
        val host = uri.host ?: return false
        val domain = Regex("(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}")
        if (uri.scheme != "https" || uri.rawUserInfo != null ||
            uri.port !in listOf(-1, 443) || !host.matches(domain) ||
            listOf(".local", ".localhost", ".internal", ".test").any { host.endsWith(it) }
        ) return false
        return openInBrowser(uri)
    }

    private fun openInBrowser(uri: URI): Boolean {
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(uri.toASCIIString()))
                .addCategory(Intent.CATEGORY_BROWSABLE))
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }
}
