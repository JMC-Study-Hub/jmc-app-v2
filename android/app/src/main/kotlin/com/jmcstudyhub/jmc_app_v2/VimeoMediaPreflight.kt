package com.jmcstudyhub.jmc_app_v2

import java.net.URI

internal object VimeoMediaPreflight {
    fun allows(url: String, method: String, headers: Map<String, String>): Boolean {
        if (method != "OPTIONS") return false
        val uri = runCatching { URI(url) }.getOrNull() ?: return false
        if (uri.scheme != "https" || uri.host != "skyfire.vimeocdn.com" ||
            uri.port !in listOf(-1, 443) || uri.rawUserInfo != null ||
            uri.rawFragment != null || !uri.rawPath.endsWith(".mp4", ignoreCase = true)
        ) return false

        val request = headers.mapKeys { (name, _) -> name.lowercase() }
        return request["origin"] == "https://player.vimeo.com" &&
            request["access-control-request-method"] in setOf("GET", "HEAD") &&
            "cookie" !in request && "authorization" !in request &&
            request["access-control-request-headers"].orEmpty().split(',').none {
                it.trim().lowercase() in setOf("cookie", "authorization")
            }
    }
}
