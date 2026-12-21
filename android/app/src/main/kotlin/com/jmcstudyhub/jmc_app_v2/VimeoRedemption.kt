package com.jmcstudyhub.jmc_app_v2

import java.util.concurrent.atomic.AtomicBoolean

/** One hosted-player redemption, bound to its canonical lesson route. */
internal class VimeoRedemption private constructor(
    val page: String,
    val productionLessonId: Long?
) {
    private var attempted = false
    private var closed = false
    private val allowedPost = AtomicBoolean()
    @Volatile var started = false
        private set

    fun begin(args: Map<*, *>?, now: Long): ByteArray? {
        if (closed || attempted) return null
        attempted = true
        val form = args?.get("body") as? String ?: return null
        val expiresAt = args["expiresAt"] as? Long ?: return null
        if (!form.matches(grantPattern) || expiresAt <= now || expiresAt - now > 45_000L) {
            return null
        }
        started = true
        allowedPost.set(true)
        return form.toByteArray(Charsets.US_ASCII)
    }

    fun allowsMainRequest(url: String, method: String, headers: Map<String, String>): Boolean =
        url == page && method == "POST" &&
            headers.keys.none { it.equals("Authorization", true) || it.equals("Cookie", true) } &&
            allowedPost.compareAndSet(true, false)

    fun close() {
        closed = true
        allowedPost.set(false)
        started = false
    }

    companion object {
        private val productionRoute = Regex(
            "https://jmcstudyhub\\.com/wp-json/jmc-mobile/v1/lessons/([1-9][0-9]{0,9})/video/player"
        )
        private val grantPattern = Regex("grant=[a-f0-9]{64}")
        private const val localPage = "https://jmc-dev.local/wp-json/jmc-mobile/v1/lessons/26541/video/player"

        fun parse(page: String, origin: String, debuggable: Boolean, productionAllowed: Boolean): VimeoRedemption? {
            if (debuggable && origin == "https://jmc-dev.local" && page == localPage) {
                return VimeoRedemption(page, null)
            }
            if (!productionAllowed || origin != "https://jmcstudyhub.com") return null
            val lessonId = productionRoute.matchEntire(page)?.groupValues?.get(1)?.toLong() ?: return null
            return VimeoRedemption(page, lessonId)
        }
    }
}
