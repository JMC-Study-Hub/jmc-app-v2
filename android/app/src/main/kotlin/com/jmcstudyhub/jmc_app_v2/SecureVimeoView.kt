package com.jmcstudyhub.jmc_app_v2

import android.app.Activity
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.http.SslError
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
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
import java.util.concurrent.atomic.AtomicBoolean

internal const val videoPilotExtra = "jmc.video_pilot"

internal fun Activity.isProductionVideoPilotArmed(): Boolean =
    packageName == richPilotPackage &&
        applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0 &&
        intent?.getBooleanExtra(videoPilotExtra, false) == true

@Suppress("DEPRECATION")
private fun Activity.isStandaloneVideoRelease(): Boolean =
    packageName == "com.jmcstudyhub.jmc_app_v2.authenticated" &&
        applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0 &&
        runCatching {
            packageManager.getActivityInfo(componentName, PackageManager.GET_META_DATA)
                .metaData?.getBoolean("jmc.standalone_video") == true
        }.getOrDefault(false)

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
    private val diagnostics = activity.isProductionVideoPilotArmed()
    private val policy = PlayerPolicy.parse(
        args,
        activity.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0,
        diagnostics || activity.isStandaloneVideoRelease()
    )
    private var webView: WebView? = null
    private var fullscreen: FrameLayout? = null
    private var fullscreenCallback: WebChromeClient.CustomViewCallback? = null
    private var previousOrientation: Int? = null
    private var ready = false
    private var closed = false
    @Volatile private var redemptionStarted = false
    private var pollingStarted = false
    private var pollInFlight = false
    private var playbackPaused = false
    private val allowedPost = AtomicBoolean()
    private val sawCaptionRequest = AtomicBoolean()
    private val sawMediaRequest = AtomicBoolean()
    private var sawPlayRequest = false
    private var sawBuffering = false
    private var sawPlayback = false
    private var sawProgress = false
    private val readyDeadline = Runnable { if (!ready) fail("ready_timeout") }
    private val poll = Runnable { pollSdk() }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "prepare" -> {
                    result.success(policy?.redeem == true && prepare())
                    return@setMethodCallHandler
                }
                "redeem" -> {
                    result.success(redeem(call.arguments as? Map<*, *>))
                    return@setMethodCallHandler
                }
                "start" -> {
                    val config = policy
                    if (config == null || config.redeem || !prepare()) {
                        fail("prepare_rejected")
                    } else {
                        handler.postDelayed(readyDeadline, 15_000)
                        webView?.loadUrl(config.page)
                    }
                }
                "exitFullscreen" -> hideFullscreen()
                "pausePlayback" -> pausePlayback()
                "resumePlayback" -> resumePlayback()
                "seekPlayback" -> seekPlayback(call.arguments as? Double)
                "playbackStalled" -> {
                    trace("playback_progress_timeout")
                    dispose()
                }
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

    private fun prepare(): Boolean {
        if (closed || webView != null) return false
        val config = policy ?: return false
        WebView.setWebContentsDebuggingEnabled(false)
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
            cacheMode = WebSettings.LOAD_NO_CACHE
        }
        CookieManager.getInstance().apply {
            // This is the application's only WebView. Disallow first-party cookies too.
            setAcceptCookie(false)
            setAcceptThirdPartyCookies(player, false)
        }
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
                val read = request.method == "GET" || request.method == "HEAD"
                val mediaPreflight = config.pilotLessonId != null &&
                    redemptionStarted && !request.isForMainFrame &&
                    VimeoMediaPreflight.allows(url, request.method, request.requestHeaders)
                val allowed = if (request.isForMainFrame) {
                    url == config.page && if (config.redeem) {
                        request.method == "POST" &&
                            request.requestHeaders.keys.none {
                                it.equals("Authorization", true) || it.equals("Cookie", true)
                            } && allowedPost.compareAndSet(true, false)
                    } else read
                } else {
                    mediaPreflight || (read && config.allowsResource(url))
                }
                if (diagnostics) {
                    when {
                        request.isForMainFrame ->
                            trace(if (allowed) "redemption_request" else "main_request_blocked")
                        config.isEmbed(url) -> trace(if (allowed) "iframe_request" else "iframe_request_blocked")
                        config.isCaptionResource(url) -> {
                            if (!allowed) trace("caption_request_blocked", config.resourceHostCode(url))
                            else if (sawCaptionRequest.compareAndSet(false, true)) trace("caption_request", config.resourceHostCode(url))
                        }
                        config.isMediaResource(url) -> {
                            if (!allowed) trace("media_request_blocked", config.resourceHostCode(url))
                            else if (mediaPreflight) trace("media_preflight_allowed")
                            else if (sawMediaRequest.compareAndSet(false, true)) trace("media_request", config.resourceHostCode(url))
                        }
                    }
                }
                return if (allowed) null else WebResourceResponse(
                    "text/plain",
                    "UTF-8",
                    ByteArrayInputStream(ByteArray(0))
                )
            }

            override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?) {
                if (url != config.page) fail("unexpected_navigation")
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (url != config.page) return
                trace("hosted_page_finished")
                view.clearHistory()
                startPolling()
            }

            override fun onPageCommitVisible(view: WebView, url: String) {
                if (url != config.page || view.url != config.page) return
                trace("hosted_page_committed")
                startPolling()
            }

            private fun startPolling() {
                if (pollingStarted || closed) return
                pollingStarted = true
                handler.post(poll)
            }

            override fun onFormResubmission(view: WebView, dontResend: Message, resend: Message) {
                dontResend.sendToTarget()
                fail("form_resubmission_blocked")
            }

            override fun onReceivedHttpError(
                view: WebView,
                request: WebResourceRequest,
                response: WebResourceResponse
            ) {
                if (request.isForMainFrame || config.isEmbed(request.url.toString())) {
                    fail(if (request.isForMainFrame) "player_http" else "iframe_http", response.statusCode)
                } else if (config.isCaptionResource(request.url.toString())) {
                    trace("caption_http", response.statusCode)
                } else if (config.isMediaResource(request.url.toString())) {
                    trace("media_http", response.statusCode)
                }
            }

            override fun onReceivedError(
                view: WebView,
                request: WebResourceRequest,
                error: WebResourceError
            ) {
                if (request.isForMainFrame || config.isEmbed(request.url.toString())) {
                    fail(if (request.isForMainFrame) "player_network" else "iframe_network", error.errorCode)
                } else if (config.isCaptionResource(request.url.toString())) {
                    trace("caption_network", error.errorCode)
                } else if (config.isMediaResource(request.url.toString())) {
                    trace("media_network", error.errorCode)
                }
            }

            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                handler.cancel()
                val url = error.url
                when {
                    url == config.page || config.isEmbed(url) -> fail("tls_rejected", error.primaryError)
                    config.isCaptionResource(url) -> trace("caption_tls_rejected", error.primaryError)
                    else -> trace("resource_tls_rejected", error.primaryError)
                }
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                fail("renderer_exit", if (detail.didCrash()) 1 else 0, rendererGone = true)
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
                val fullscreenFrame = FrameLayout(root.context).apply {
                    setBackgroundColor(Color.BLACK)
                    setOnApplyWindowInsetsListener { _, insets ->
                        applyFullscreenInsets(this, insets)
                        insets
                    }
                    addView(view, FrameLayout.LayoutParams(-1, -1))
                }
                fullscreen = fullscreenFrame
                fullscreenCallback = callback
                root.addView(
                    fullscreenFrame,
                    ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                )
                root.rootWindowInsets?.let { applyFullscreenInsets(fullscreenFrame, it) }
                fullscreenFrame.requestApplyInsets()
                trace("fullscreen_enter")
                notifyVimeoFullscreen(true)
                channel.invokeMethod("fullscreen", true)
                previousOrientation = activity.requestedOrientation
                activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            }

            override fun onHideCustomView() = hideFullscreen()
        }
        container.addView(player, FrameLayout.LayoutParams(-1, -1))
        return true
    }

    private fun redeem(args: Map<*, *>?): Boolean {
        val config = policy ?: return false
        val player = webView ?: return false
        if (!config.redeem || closed || redemptionStarted) return false
        redemptionStarted = true
        val form = args?.get("body") as? String ?: return false
        val expiresAt = args["expiresAt"] as? Long ?: return false
        if (form.length != 70 || !form.matches(Regex("grant=[a-f0-9]{64}")) ||
            expiresAt - System.currentTimeMillis() !in 1L..45_000L
        ) {
            trace("redemption_input_rejected")
            return false
        }
        allowedPost.set(true)
        handler.postDelayed(readyDeadline, 15_000)
        // postUrl sends form data and lets Chromium use the genuine page origin.
        val bytes = form.toByteArray(Charsets.US_ASCII)
        return runCatching { player.postUrl(config.page, bytes) }
            .onSuccess { trace("redemption_started") }
            .onFailure { trace("redemption_webview_rejected") }
            .isSuccess
    }

    private fun pollSdk() {
        val player = webView ?: return
        val config = policy ?: return
        if (closed || playbackPaused || pollInFlight) return
        if (player.url != config.page) return fail("unexpected_poll_page")
        pollInFlight = true
        player.evaluateJavascript(config.sdkPoll) { raw ->
            pollInFlight = false
            if (closed || webView !== player) return@evaluateJavascript
            if (playbackPaused) return@evaluateJavascript
            if (player.url != config.page || raw == null || raw.length > 8192) {
                fail("invalid_sdk_result")
                return@evaluateJavascript
            }
            val entries = runCatching { JSONArray(raw) }.getOrNull()
            if (entries == null || entries.length() > 48) {
                fail("invalid_sdk_batch")
                return@evaluateJavascript
            }
            val events = (0 until entries.length()).mapNotNull { index ->
                val event = entries.optJSONObject(index) ?: return@mapNotNull null
                val type = event.opt("type") as? String ?: return@mapNotNull null
                when (type) {
                    "frame_validated", "caption_active", "caption_inactive", "caption_query_error",
                    "caption_cue_seen", "sdk_ready_error", "sdk_playback_error",
                    "sdk_command_error" -> {
                        trace(type)
                        return@mapNotNull null
                    }
                    "caption_tracks" -> {
                        val count = event.optInt("count", -1)
                        if (count in 0..100) trace(type, count)
                        return@mapNotNull null
                    }
                    "caption_autogen_track", "caption_autogen_selected" -> {
                        val language = event.opt("language") as? String
                        if (language != null && autogenLanguage.matches(language)) {
                            val lesson = config.pilotLessonId
                            if (lesson != null) Log.i("JMC_VIMEO_PILOT", "lesson=$lesson $type language=$language")
                        }
                        return@mapNotNull null
                    }
                    "exitFullscreen" -> {
                        hideFullscreen()
                        return@mapNotNull null
                    }
                }
                val time = (event.opt("at") as? Number)?.toDouble() ?: return@mapNotNull null
                if (type !in sdkEventTypes || !time.isFinite() || time < 0) return@mapNotNull null
                if (type == "ready") {
                    ready = true
                    trace("sdk_ready")
                    handler.removeCallbacks(readyDeadline)
                }
                if (type == "playing" && !sawPlayback) {
                    sawPlayback = true
                    trace("first_playing")
                }
                if (type == "play" && !sawPlayRequest) {
                    sawPlayRequest = true
                    trace("play_requested")
                }
                if (type == "bufferstart" && !sawBuffering) {
                    sawBuffering = true
                    trace("first_buffer_start")
                }
                if (type == "timeupdate" || type == "seeked") {
                    val seconds = (event.opt("seconds") as? Number)?.toDouble()
                        ?: return@mapNotNull null
                    val duration = (event.opt("duration") as? Number)?.toDouble()
                        ?: return@mapNotNull null
                    if (!seconds.isFinite() || !duration.isFinite() ||
                        duration <= 0 || seconds < 0 || seconds > duration
                    ) return@mapNotNull null
                    if (type == "timeupdate" && sawPlayback && seconds > 0 && !sawProgress) {
                        sawProgress = true
                        trace("first_playback_progress")
                    }
                    mapOf("type" to type, "at" to time, "seconds" to seconds, "duration" to duration)
                } else {
                    mapOf("type" to type, "at" to time)
                }
            }
            if (events.isNotEmpty()) channel.invokeMethod("events", events)
            handler.postDelayed(poll, 200)
        }
    }

    private fun pausePlayback() {
        if (closed || playbackPaused) return
        val player = webView ?: return
        val config = policy ?: return
        if (!ready || player.url != config.page) return fail("pause_unavailable")
        playbackPaused = true
        handler.removeCallbacks(poll)
        // WebView.onPause alone does not guarantee pausing embedded media.
        player.evaluateJavascript(
            "window.__jmcVimeoSdkEvents?.pause?.() === true"
        ) { result ->
            if (!closed && webView === player && result != "true") fail("pause_unavailable")
        }
        player.onPause()
        trace("playback_paused")
    }

    private fun resumePlayback() {
        if (closed || !playbackPaused) return
        val player = webView ?: return
        playbackPaused = false
        player.onResume()
        // Keep the existing Vimeo instance and position. Playback can resume
        // through the original controls without another grant or autoplay.
        if (!pollInFlight) handler.post(poll)
        trace("playback_resumed")
    }

    private fun seekPlayback(seconds: Double?) {
        val player = webView ?: return
        val config = policy ?: return
        if (closed || playbackPaused || !ready || player.url != config.page ||
            seconds == null || !seconds.isFinite() || seconds <= 0.0) return
        player.evaluateJavascript("window.__jmcVimeoSdkEvents?.seek?.($seconds)", null)
    }

    private fun hideFullscreen(notifyPlayer: Boolean = true) {
        val frame = fullscreen ?: return
        val callback = fullscreenCallback
        fullscreen = null
        fullscreenCallback = null
        (frame.parent as? ViewGroup)?.removeView(frame)
        frame.removeAllViews()
        if (notifyPlayer) callback?.onCustomViewHidden()
        previousOrientation?.let { activity.requestedOrientation = it }
        previousOrientation = null
        trace("fullscreen_exit")
        if (!closed) {
            notifyVimeoFullscreen(false)
            channel.invokeMethod("fullscreen", false)
        }
    }

    @Suppress("DEPRECATION")
    private fun applyFullscreenInsets(frame: FrameLayout, insets: WindowInsets) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val safe = insets.getInsetsIgnoringVisibility(
                WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or
                    WindowInsets.Type.mandatorySystemGestures()
            )
            frame.setPadding(safe.left, safe.top, safe.right, safe.bottom)
        } else {
            val cutout = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) insets.displayCutout else null
            frame.setPadding(
                maxOf(insets.stableInsetLeft, insets.systemWindowInsetLeft, cutout?.safeInsetLeft ?: 0),
                maxOf(insets.stableInsetTop, insets.systemWindowInsetTop, cutout?.safeInsetTop ?: 0),
                maxOf(insets.stableInsetRight, insets.systemWindowInsetRight, cutout?.safeInsetRight ?: 0),
                maxOf(insets.stableInsetBottom, insets.systemWindowInsetBottom, cutout?.safeInsetBottom ?: 0)
            )
        }
    }

    private fun notifyVimeoFullscreen(shown: Boolean) {
        val config = policy ?: return
        val player = webView ?: return
        if (config.redeem && player.url == config.page) {
            player.evaluateJavascript(
                "window.__jmcVimeoSdkEvents?.setFullscreen?.($shown)", null
            )
        }
    }

    private fun trace(stage: String, code: Int? = null) {
        val lesson = policy?.pilotLessonId ?: return
        Log.i("JMC_VIMEO_PILOT", "lesson=$lesson $stage" + if (code == null) "" else " code=$code")
    }

    private fun fail(stage: String, code: Int? = null, rendererGone: Boolean = false) {
        if (closed) return
        trace(stage, code)
        channel.invokeMethod(if (rendererGone) "rendererExited" else "error", null)
        release(rendererGone)
    }

    override fun dispose() = release()

    private fun release(rendererGone: Boolean = false) {
        if (closed) return
        closed = true
        allowedPost.set(false)
        channel.setMethodCallHandler(null)
        handler.removeCallbacksAndMessages(null)
        hideFullscreen(notifyPlayer = !rendererGone)
        val player = webView ?: return
        webView = null
        container.removeView(player)
        if (!rendererGone) {
            player.stopLoading()
            player.onPause()
        }
        player.destroy()
        trace("disposed")
    }
}

private val autogenLanguage = Regex("[a-z]{2,3}(?:-[a-z]{2})?-x-autogen")

private val sdkEventTypes = setOf(
    "ready", "play", "playing", "pause", "ended", "bufferstart", "bufferend",
    "seeking", "seeked", "timeupdate", "error"
)

private class PlayerPolicy(
    val page: String,
    private val origin: String,
    private val videoId: String?,
    private val resourceHosts: Set<String>,
    val redeem: Boolean,
    val pilotLessonId: Int? = null
) {
    fun isEmbed(url: String): Boolean {
        val parsed = secureUri(url) ?: return false
        return parsed.host == "player.vimeo.com" && if (redeem) {
            parsed.rawPath.matches(videoPath) &&
                parsed.rawQuery == "title=0&byline=0&portrait=0&autoplay=0"
        } else {
            parsed.rawPath == "/video/$videoId"
        }
    }

    fun allowsResource(url: String): Boolean {
        val parsed = secureUri(url) ?: return false
        if (redeem) {
            return parsed.host == "vimeocdn.com" ||
                parsed.host.endsWith(".vimeocdn.com") ||
                VimeoCaptionResource.allows(parsed) ||
                (parsed.host == "player.vimeo.com" &&
                    (!parsed.rawPath.matches(videoPath) || isEmbed(url)))
        }
        return originOf(parsed) == origin ||
            parsed.host in resourceHosts ||
            (parsed.host == "player.vimeo.com" &&
                (!parsed.rawPath.startsWith("/video/") || isEmbed(url)))
    }

    fun isCaptionResource(url: String): Boolean {
        val path = secureUri(url)?.rawPath ?: return false
        return path.endsWith(".vtt", ignoreCase = true) ||
            path.contains("/texttrack", ignoreCase = true)
    }

    fun isMediaResource(url: String): Boolean =
        secureUri(url)?.rawPath?.let { mediaPath.containsMatchIn(it) } == true

    // Report only classifications of known origins, never the request URL.
    fun resourceHostCode(url: String): Int {
        val host = secureUri(url)?.host ?: return 0
        return when {
            host == "player.vimeo.com" -> 1
            host == "captions.cloud.vimeo.com" -> 2
            host == "vimeocdn.com" || host.endsWith(".vimeocdn.com") -> 3
            host == "captions.vimeo.com" -> 4
            else -> 0
        }
    }

    // Poll the trusted top document. No JavaScript interface is exposed to frames.
    val sdkPoll = """
        (() => {
          if (location.origin !== ${JSONObject.quote(origin)} ||
              location.href !== new URL(${JSONObject.quote(page)}).href) return null;
          const frames = [...document.querySelectorAll('iframe')];
          const expectedId = ${videoId?.let { JSONObject.quote(it) } ?: "null"};
          const matches = frames.filter(frame => {
            if (!frame.hasAttribute('src') || frame.hasAttribute('srcdoc')) return false;
            const src = new URL(frame.src);
            return src.origin === 'https://player.vimeo.com' &&
              !src.username && !src.password && !src.hash &&
              (expectedId ? src.pathname === '/video/' + expectedId :
                new RegExp('^/video/[1-9][0-9]{0,19}$').test(src.pathname) &&
                src.search === '?title=0&byline=0&portrait=0&autoplay=0');
          });
          const key = '__jmcVimeoSdkEvents';
          if (window[key] && (frames.length !== 1 || matches[0] !== window[key].frame)) {
            return null;
          }
          if (matches.length !== 1 || frames.length !== 1) return [];
          if (!window[key]) {
            const frame = matches[0];
            const events = [];
            const state = {frame, src: frame.src, events, ready: false, lastPing: -Infinity};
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
              if (type === 'timeupdate' && events[events.length - 1]?.type === type) events.pop();
              if (events.length === 48) events.splice(1, 1);
              events.push(event);
            }
            const types = ${JSONArray(sdkEventTypes.filter { it != "ready" })};
            if (${redeem}) {
              // The backend CSP blocks top-page scripts. Use the same iframe
              // event transport as Vimeo's SDK without changing the document.
              const playerOrigin = 'https://player.vimeo.com';
              const send = message => {
                if (frame.isConnected && frame.src === state.src) {
                  frame.contentWindow?.postMessage(message, playerOrigin);
                }
              };
              state.ping = () => send({method: 'ping'});
              state.setFullscreen = value => send({method: 'fullscreenchange', value});
              state.pause = () => {
                if (!state.ready || !frame.isConnected || frame.src !== state.src) return false;
                send({method: 'pause'});
                return true;
              };
              state.seek = seconds => {
                if (state.ready && Number.isFinite(seconds) && seconds > 0) {
                  send({method: 'setCurrentTime', value: seconds});
                }
              };
              const diagnose = ${pilotLessonId != null};
              const note = (type, count) => {
                if (diagnose && events.length < 48) events.push({type, count});
              };
              const noteAutogen = (type, language) => {
                if (diagnose && events.length < 48 && typeof language === 'string' &&
                    /^[a-z]{2,3}(?:-[a-z]{2})?-x-autogen$/.test(language)) {
                  events.push({type, language});
                }
              };
              note('frame_validated');
              window.addEventListener('message', event => {
                if (!event.isTrusted || event.origin !== playerOrigin ||
                    event.source !== frame.contentWindow || frame.src !== state.src) return;
                let message = event.data;
                if (typeof message === 'string') {
                  if (message.length > 8192) return;
                  try { message = JSON.parse(message); } catch (_) { return; }
                }
                if (!message || typeof message !== 'object') return;
                if (message.event === 'error') {
                  const method = message.data?.method;
                  if (method === 'getTextTracks' || method === 'enableTextTrack' ||
                      method === 'disableTextTrack') {
                    note('caption_query_error');
                  } else if (!method || method === 'ready' || method === 'play' || method === 'pause') {
                    note(method === 'ready' ? 'sdk_ready_error' : 'sdk_playback_error');
                    emit('error');
                  } else {
                    note('sdk_command_error');
                  }
                } else if (message.event === 'ready' || message.method === 'ping') {
                  if (state.ready) return;
                  state.ready = true;
                  emit('ready');
                  for (const type of types) send({method: 'addEventListener', value: type});
                  if (diagnose) {
                    for (const type of ['texttrackchange', 'cuechange']) {
                      send({method: 'addEventListener', value: type});
                    }
                    send({method: 'getTextTracks'});
                  }
                } else if (message.event === 'exitFullscreen' && state.ready) {
                  emit('exitFullscreen');
                } else if (message.method === 'getTextTracks' && Array.isArray(message.value)) {
                  note('caption_tracks', Math.min(message.value.length, 100));
                  for (const track of message.value.slice(0, 100)) {
                    noteAutogen('caption_autogen_track', track?.language);
                  }
                } else if (message.event === 'texttrackchange') {
                  note(message.data?.language ? 'caption_active' : 'caption_inactive');
                  noteAutogen('caption_autogen_selected', message.data?.language);
                } else if (message.event === 'cuechange' && !state.sawCue && message.data?.cues?.length > 0) {
                  state.sawCue = true;
                  note('caption_cue_seen');
                } else if (types.includes(message.event)) {
                  emit(message.event, message.data);
                  if (diagnose && message.event === 'playing' && !state.queriedOnPlay) {
                    state.queriedOnPlay = true;
                    send({method: 'getTextTracks'});
                  }
                }
              });
            } else {
              if (!window.Vimeo || typeof Vimeo.Player !== 'function') {
                delete window[key];
                return [];
              }
              try {
                const player = new Vimeo.Player(frame);
                state.pause = () => {
                  if (!state.ready || !frame.isConnected || frame.src !== state.src) return false;
                  player.pause().catch(() => emit('error'));
                  return true;
                };
                for (const type of types) player.on(type, data => emit(type, data));
                player.ready().then(() => {
                  state.ready = true;
                  emit('ready');
                }, () => emit('error'));
              } catch (_) {
                emit('error');
              }
            }
          }
          const state = window[key];
          if (state.src !== matches[0].src) return null;
          const now = performance.now();
          if (state.ping && !state.ready && now - state.lastPing >= 1000) {
            state.lastPing = now;
            state.ping();
          }
          return state.events.splice(0, 48);
        })();
    """.trimIndent()

    companion object {
        private val hostPattern = Regex(
            "^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$"
        )
        private val videoPath = Regex("/video/[1-9][0-9]{0,19}")
        private val mediaPath = Regex("\\.(?:m3u8|mpd|m4s|mp4|ts|webm)$", RegexOption.IGNORE_CASE)

        private fun secureUri(value: String): URI? =
            runCatching { URI(value) }.getOrNull()?.takeIf {
                it.scheme == "https" && it.port in listOf(-1, 443) &&
                    it.rawUserInfo == null && it.rawFragment == null &&
                    it.host?.matches(hostPattern) == true
            }

        private fun originOf(uri: URI): String = "https://${uri.host}"

        fun parse(args: Map<*, *>?, debuggable: Boolean, productionPilotAllowed: Boolean): PlayerPolicy? {
            val page = args?.get("page") as? String ?: return null
            val origin = args["origin"] as? String ?: return null
            val parsed = secureUri(page) ?: return null
            if (args["redeem"] == true) {
                val local = origin == "https://jmc-dev.local" &&
                    page == "$origin/wp-json/jmc-mobile/v1/lessons/26541/video/player"
                val pilotLesson = if (productionPilotAllowed && origin == "https://jmcstudyhub.com")
                    productionPilotLessons.firstOrNull { page == "$origin/wp-json/jmc-mobile/v1/lessons/$it/video/player" }
                else null
                if (!(debuggable && local) && pilotLesson == null) return null
                return PlayerPolicy(page, origin, null, emptySet(), true, pilotLesson)
            }
            val videoId = args["videoId"] as? String ?: return null
            val hosts = args["resourceHosts"] as? List<*> ?: return null
            if (originOf(parsed) != origin || parsed.host == "player.vimeo.com" ||
                !videoId.matches(Regex("[1-9][0-9]{0,19}")) ||
                hosts.any { it !is String || !it.matches(hostPattern) }
            ) return null
            return PlayerPolicy(page, origin, videoId, hosts.filterIsInstance<String>().toSet(), false)
        }

        private val productionPilotLessons = setOf(178432, 178433, 178434, 173375, 173376, 173377)
    }
}
