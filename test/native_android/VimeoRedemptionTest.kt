package com.jmcstudyhub.jmc_app_v2

private const val origin = "https://jmcstudyhub.com"
private const val now = 100_000L
private val form = "grant=" + "a".repeat(64)
private val validGrant = mapOf("body" to form, "expiresAt" to now + 45_000L)
private fun page(id: Long) = "$origin/wp-json/jmc-mobile/v1/lessons/$id/video/player"
private fun production(id: Long) = checkNotNull(VimeoRedemption.parse(page(id), origin, false, true))

fun main() {
    val lessons = listOf(
        178432L, 178433L, 178434L, 173375L, 173376L, 173377L,
        187997L, 187998L, 187999L, 188000L, 188021L, 188022L, 188023L, 188024L,
        7000000002L, 9999999999L, 1L
    )
    for (lesson in lessons) {
        val player = production(lesson)
        check(player.productionLessonId == lesson)
        check(!player.started)
        check(!player.allowsMainRequest(page(lesson), "POST", emptyMap()))
        check(player.begin(validGrant, now)?.decodeToString() == form)
        check(player.started)
        check(!player.allowsMainRequest(page(lesson), "GET", emptyMap()))
        check(!player.allowsMainRequest(page(lesson + 1), "POST", emptyMap()))
        check(!player.allowsMainRequest(page(lesson), "POST", mapOf("authorization" to "fixture")))
        check(!player.allowsMainRequest(page(lesson), "POST", mapOf("COOKIE" to "fixture")))
        check(player.allowsMainRequest(page(lesson), "POST", emptyMap()))
        check(!player.allowsMainRequest(page(lesson), "POST", emptyMap()))
        check(player.begin(validGrant, now) == null)
        player.close()
        check(!player.started)
        check(player.begin(validGrant, now) == null)
    }
    println("PASS: all 14 existing lessons and 3 dynamic numeric routes, inert preparation and one-use redemption")

    val canonical = page(7000000002L)
    for (invalid in listOf(
        canonical.replace("https:", "http:"), canonical.replace("jmcstudyhub.com", "www.jmcstudyhub.com"),
        canonical.replace("jmcstudyhub.com", "jmcstudyhub.com.evil.example"),
        canonical.replace("jmcstudyhub.com", "user@jmcstudyhub.com"),
        canonical.replace("jmcstudyhub.com", "jmcstudyhub.com:443"),
        canonical.replace("jmcstudyhub.com", "jmcstudyhub.com:444"),
        "$canonical?grant=abc", "$canonical#fragment", "$canonical/", "$canonical\n",
        canonical.replace("7000000002", "07000000002"), canonical.replace("7000000002", "%37"),
        page(0), page(-1), page(10000000000L), canonical.replace("/video/player", "/video/grant"),
        canonical.replace("/lessons/", "/courses/"), canonical.replace("/lessons/", "/lessons/../lessons/")
    )) {
        check(VimeoRedemption.parse(invalid, origin, true, true) == null) { "Accepted invalid route: $invalid" }
    }
    check(VimeoRedemption.parse(canonical, "https://evil.example", true, true) == null)
    check(VimeoRedemption.parse(canonical, origin, true, false) == null)
    val localOrigin = "https://jmc-dev.local"
    val local = "$localOrigin/wp-json/jmc-mobile/v1/lessons/26541/video/player"
    check(VimeoRedemption.parse(local, localOrigin, true, false)?.productionLessonId == null)
    check(VimeoRedemption.parse(local, localOrigin, true, false) != null)
    check(VimeoRedemption.parse(local, localOrigin, false, true) == null)
    check(VimeoRedemption.parse(local.replace("26541", "26542"), localOrigin, true, true) == null)
    println("PASS: origin, route, release enablement and LocalWP boundaries")

    for (invalid in listOf(
        null, emptyMap<String, Any>(), validGrant + ("body" to "grant=bad"),
        validGrant + ("body" to form.uppercase()), validGrant + ("body" to "$form&extra=1"),
        validGrant + ("expiresAt" to now), validGrant + ("expiresAt" to now - 1),
        validGrant + ("expiresAt" to now + 45_001), validGrant + ("expiresAt" to "145000")
    )) {
        val player = production(7000000002L)
        check(player.begin(invalid, now) == null)
        check(!player.started)
        check(!player.allowsMainRequest(canonical, "POST", emptyMap()))
        check(player.begin(validGrant, now) == null)
    }
    val closed = production(7000000002L)
    check(closed.begin(validGrant, now) != null)
    closed.close()
    check(!closed.allowsMainRequest(canonical, "POST", emptyMap()))
    val recovery = production(7000000002L)
    check(!recovery.allowsMainRequest(canonical, "POST", emptyMap()))
    val freshGrant = validGrant + ("body" to "grant=" + "b".repeat(64))
    check(recovery.begin(freshGrant, now) != null)
    check(recovery.allowsMainRequest(canonical, "POST", emptyMap()))
    println("PASS: malformed, expired and replayed grants, closure and fresh renderer redemption")
}
