package com.jmcstudyhub.jmc_app_v2

import java.net.URI

internal object VimeoCaptionResource {
    private val captionPath = Regex("/captions/[1-9][0-9]{0,19}\\.vtt")
    private val versionedPath = Regex("/captions/[1-9][0-9]{0,19}(?:-[1-9][0-9]{0,9})?\\.vtt")
    private val expiry = Regex("expires=[0-9]{1,12}")
    private val signature = Regex("sig=[a-f0-9]{40}")

    fun allows(uri: URI): Boolean {
        if (uri.scheme != "https" || uri.port !in listOf(-1, 443) ||
            uri.rawUserInfo != null || uri.rawFragment != null) return false
        return when (uri.host) {
            "captions.cloud.vimeo.com" -> captionPath.matches(uri.rawPath)
            "captions.vimeo.com" -> {
                if (!versionedPath.matches(uri.rawPath)) return false
                val query = uri.rawQuery?.split('&') ?: return false
                query.size == 2 && query.any(expiry::matches) && query.any(signature::matches)
            }
            else -> false
        }
    }
}
