package com.jmcstudyhub.jmc_app_v2

import android.app.Activity
import android.content.Context
import android.graphics.Color
import android.net.http.SslError
import android.os.Handler
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.net.URI

internal class SecureVimeoViewFactory(
    private val activity: Activity,
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        SecureVimeoView(activity, context, messenger, viewId, args as? Map<*, *>)
}

private class SecureVimeoView(
    private val activity: Activity,
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    args: Map<*, *>?
) : PlatformView {
    private val container = FrameLayout(context)
    private val channel = MethodChannel(messenger, "jmc/vimeo_player/$viewId")
    private val handler = Handler(Looper.getMainLooper())
    private val policy = PlayerPolicy.parse(args)
    private var webView: WebView? = null
    private var fullscreen: View? = null
    private var fullscreenCallback: WebChromeClient.CustomViewCallback? = null
    private var ready = false
    private var closed = false
    private val readyDeadline = Runnable { if (!ready) fail() }
    private val poll = Runnable { pollSdk() }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start()
                "exitFullscreen" -> hideFullscreen()
                "close" -> dispose()
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            result.success(null)
        }
    }

    override fun getView(): View = container

    private fun start() {
        if (closed || webView != null) return
        val config = policy ?: return fail()
        val player = WebView(container.context)
        webView = player
        player.settings.apply {
            javaScriptEnabled = true
            allowFileAccess = false
            allowContentAccess = false
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            setGeolocationEnabled(false)
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            mediaPlaybackRequiresUserGesture = true
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(player, false)
        player.setDownloadListener { _, _, _, _, _ -> }
        player.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView,
                request: WebResourceRequest
            ): Boolean = request.isForMainFrame ||
                request.method != "GET" ||
                !config.isEmbed(request.url.toString())

            @Suppress("DEPRECATION")
            override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean = true

            override fun shouldInterceptRequest(
                view: WebView,
                request: WebResourceRequest
            ): WebResourceResponse? {
                val url = request.url.toString()
                val allowed = request.method in setOf("GET", "HEAD") &&
                    if (request.isForMainFrame) url == config.page else config.allowsResource(url)
                return if (allowed) null else WebResourceResponse(
                    "text/plain",
                    "UTF-8",
                    ByteArrayInputStream(ByteArray(0))
                )
            }

            override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?) {
                if (url != config.page) fail()
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (url != config.page) return
                handler.removeCallbacks(poll)
                handler.post(poll)
            }

            override fun onReceivedHttpError(
                view: WebView,
                request: WebResourceRequest,
                response: WebResourceResponse
            ) {
                if (request.isForMainFrame || config.isEmbed(request.url.toString())) fail()
            }

            override fun onReceivedError(
                view: WebView,
                request: WebResourceRequest,
                error: WebResourceError
            ) {
                if (request.isForMainFrame || config.isEmbed(request.url.toString())) fail()
            }

            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                handler.cancel()
                fail()
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                fail()
                return true
            }
        }
        player.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: PermissionRequest) = request.deny()

            override fun onShowCustomView(view: View, callback: CustomViewCallback) {
                val root = activity.window.decorView as? ViewGroup
                if (closed || !ready || root == null || fullscreen != null || view.parent != null) {
                    callback.onCustomViewHidden()
                    return
                }
                view.setBackgroundColor(Color.BLACK)
                fullscreen = view
                fullscreenCallback = callback
                root.addView(
                    view,
                    ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                )
                channel.invokeMethod("fullscreen", true)
            }

            override fun onHideCustomView() = hideFullscreen()
        }
        container.addView(player, FrameLayout.LayoutParams(-1, -1))
        handler.postDelayed(readyDeadline, 15_000)
        // Let Chromium derive the referrer from the actual HTTPS document.
        player.loadUrl(config.page)
    }

    private fun pollSdk() {
        val player = webView ?: return
        val config = policy ?: return
        if (closed || player.url != config.page) return fail()
        player.evaluateJavascript(config.sdkPoll) { raw ->
            if (closed || webView !== player) return@evaluateJavascript
            if (player.url != config.page || raw == null || raw.length > 8192) {
                fail()
                return@evaluateJavascript
            }
            val entries = runCatching { JSONArray(raw) }.getOrNull()
            if (entries == null || entries.length() > 48) {
                fail()
                return@evaluateJavascript
            }
            val events = (0 until entries.length()).mapNotNull { index ->
                val event = entries.optJSONObject(index) ?: return@mapNotNull null
                val type = event.opt("type") as? String ?: return@mapNotNull null
                val time = (event.opt("at") as? Number)?.toDouble() ?: return@mapNotNull null
                if (type !in sdkEventTypes || !time.isFinite() || time < 0) return@mapNotNull null
                if (type == "ready") {
                    ready = true
                    handler.removeCallbacks(readyDeadline)
                }
                if (type == "timeupdate" || type == "seeked") {
                    val seconds = (event.opt("seconds") as? Number)?.toDouble()
                        ?: return@mapNotNull null
                    val duration = (event.opt("duration") as? Number)?.toDouble()
                        ?: return@mapNotNull null
                    if (!seconds.isFinite() || !duration.isFinite() ||
                        duration <= 0 || seconds < 0 || seconds > duration
                    ) return@mapNotNull null
                    mapOf("type" to type, "at" to time, "seconds" to seconds, "duration" to duration)
                } else {
                    mapOf("type" to type, "at" to time)
                }
            }
            if (events.isNotEmpty()) channel.invokeMethod("events", events)
            handler.postDelayed(poll, 200)
        }
    }

    private fun hideFullscreen() {
        val view = fullscreen ?: return
        val callback = fullscreenCallback
        fullscreen = null
        fullscreenCallback = null
        (view.parent as? ViewGroup)?.removeView(view)
        callback?.onCustomViewHidden()
        if (!closed) channel.invokeMethod("fullscreen", false)
    }

    private fun fail() {
        if (closed) return
        channel.invokeMethod("error", null)
        dispose()
    }

    override fun dispose() {
        if (closed) return
        closed = true
        channel.setMethodCallHandler(null)
        handler.removeCallbacksAndMessages(null)
        hideFullscreen()
        val player = webView ?: return
        webView = null
        container.removeView(player)
        player.stopLoading()
        player.onPause()
        player.destroy()
    }
}

private val sdkEventTypes = setOf(
    "ready", "playing", "pause", "ended", "bufferstart", "bufferend",
    "seeking", "seeked", "timeupdate", "error"
)

private class PlayerPolicy(
    val page: String,
    private val origin: String,
    private val videoId: String,
    private val resourceHosts: Set<String>
) {
    fun isEmbed(url: String): Boolean {
        val parsed = secureUri(url) ?: return false
        return parsed.host == "player.vimeo.com" && parsed.rawPath == "/video/$videoId"
    }

    fun allowsResource(url: String): Boolean {
        val parsed = secureUri(url) ?: return false
        return originOf(parsed) == origin ||
            parsed.host in resourceHosts ||
            (parsed.host == "player.vimeo.com" &&
                (!parsed.rawPath.startsWith("/video/") || isEmbed(url)))
    }

    // Poll the trusted top document. No JavaScript interface is exposed to frames.
    val sdkPoll = """
        (() => {
          if (location.origin !== ${JSONObject.quote(origin)} ||
              location.href !== new URL(${JSONObject.quote(page)}).href) return null;
          const frames = [...document.querySelectorAll('iframe[src]')];
          const matches = frames.filter(frame => {
            const src = new URL(frame.src);
            return src.origin === 'https://player.vimeo.com' &&
              !src.username && !src.password && !src.hash && src.pathname === '/video/$videoId';
          });
          const key = '__jmcVimeoSdkEvents';
          if (window[key] && (frames.length !== 1 || matches[0] !== window[key].frame)) {
            return null;
          }
          if (matches.length !== 1 || frames.length !== 1) return [];
          if (!window[key]) {
            if (!window.Vimeo || typeof Vimeo.Player !== 'function') return [];
            const frame = matches[0];
            const events = [];
            const state = {frame, events, ready: false};
            window[key] = state;
            function emit(type, data) {
              if (type !== 'ready' && type !== 'error' && !state.ready) return;
              const event = {type, at: performance.now()};
              if (type === 'timeupdate' || type === 'seeked') {
                if (!data || !Number.isFinite(data.seconds) ||
                    !Number.isFinite(data.duration)) return;
                event.seconds = data.seconds;
                event.duration = data.duration;
              }
              if (events.length === 48) {
                events.length = 0;
                events.push({type: 'error', at: performance.now()});
                return;
              }
              events.push(event);
            }
            try {
              const player = new Vimeo.Player(frame);
              for (const type of ${JSONArray(sdkEventTypes.filter { it != "ready" })}) {
                player.on(type, data => emit(type, data));
              }
              player.ready().then(() => {
                state.ready = true;
                emit('ready');
              }, () => emit('error'));
            } catch (_) {
              emit('error');
            }
          }
          return window[key].events.splice(0, 48);
        })();
    """.trimIndent()

    companion object {
        private val hostPattern = Regex(
            "^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$"
        )

        private fun secureUri(value: String): URI? =
            runCatching { URI(value) }.getOrNull()?.takeIf {
                it.scheme == "https" && it.port in listOf(-1, 443) &&
                    it.rawUserInfo == null && it.rawFragment == null &&
                    it.host?.matches(hostPattern) == true
            }

        private fun originOf(uri: URI): String = "https://${uri.host}"

        fun parse(args: Map<*, *>?): PlayerPolicy? {
            val page = args?.get("page") as? String ?: return null
            val origin = args["origin"] as? String ?: return null
            val videoId = args["videoId"] as? String ?: return null
            val hosts = args["resourceHosts"] as? List<*> ?: return null
            val parsed = secureUri(page) ?: return null
            if (originOf(parsed) != origin || parsed.host == "player.vimeo.com" ||
                !videoId.matches(Regex("[1-9][0-9]{0,19}")) ||
                hosts.any { it !is String || !it.matches(hostPattern) }
            ) return null
            return PlayerPolicy(page, origin, videoId, hosts.filterIsInstance<String>().toSet())
        }
    }
}
