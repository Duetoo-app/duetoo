package com.dutoo.dutoo.notifications

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-23-09 */
class NotificationRateLimiterTest {
    private var nowMs = 1_000L
    private val limiter = NotificationRateLimiter(now = { nowMs }, maxTrackedIds = 4)

    private fun payload(
        key: String = "k1",
        pkg: String = "com.app",
        title: String = "t",
        text: String = "x",
        flags: Int = 0
    ) = ForwardPayload(key, pkg, title, text, nowMs, flags, 0, false)

    @Test
    fun exactDuplicate_dropped() {
        val p = payload()
        assertTrue(limiter.evaluatePost(1L, p) is NotificationRateLimiter.LimitDecision.Allow)
        val again = limiter.evaluatePost(1L, p)
        assertEquals(
            DropReason.DUPLICATE,
            (again as NotificationRateLimiter.LimitDecision.Drop).reason
        )
    }

    @Test
    fun coalescing_trailingFlush() {
        val first = payload(title = "a")
        assertTrue(limiter.evaluatePost(1L, first) is NotificationRateLimiter.LimitDecision.Allow)
        nowMs += 100
        val second = payload(title = "b")
        val coalesced = limiter.evaluatePost(1L, second)
        assertTrue(coalesced is NotificationRateLimiter.LimitDecision.Coalesce)
        nowMs += 1_000
        val flushed = limiter.flush(nowMs)
        assertEquals(1, flushed.size)
        assertEquals("b", flushed[0].second.title)
    }

    @Test
    fun crossKeyRepost_dropped() {
        assertTrue(
            limiter.evaluatePost(1L, payload(key = "a", title = "same", text = "body"))
                is NotificationRateLimiter.LimitDecision.Allow
        )
        nowMs += 500
        val other = limiter.evaluatePost(
            2L,
            payload(key = "b", title = "same", text = "body")
        )
        assertEquals(
            DropReason.DUPLICATE,
            (other as NotificationRateLimiter.LimitDecision.Drop).reason
        )
    }

    @Test
    fun perAppAndGlobalBuckets() {
        // Exhaust per-app burst (6) quickly.
        var allowed = 0
        var limited = 0
        repeat(10) { i ->
            nowMs += 1
            when (
                limiter.evaluatePost(
                    100L + i,
                    payload(key = "k$i", title = "t$i", text = "x$i")
                )
            ) {
                is NotificationRateLimiter.LimitDecision.Allow -> allowed++
                is NotificationRateLimiter.LimitDecision.Drop -> limited++
                else -> Unit
            }
        }
        assertEquals(6, allowed)
        assertTrue(limited >= 1)

        // Refill after 1s adds ~2 tokens at 2/s.
        nowMs += 1_000
        val after = limiter.evaluatePost(999L, payload(key = "later", title = "n", text = "m"))
        assertTrue(after is NotificationRateLimiter.LimitDecision.Allow)
    }

    @Test
    fun trackedIdLru_eviction() {
        repeat(5) { i ->
            nowMs += 2_000
            limiter.evaluatePost(
                i.toLong(),
                payload(key = "k$i", title = "t$i", text = "x$i", pkg = "com.p$i")
            )
        }
        assertEquals(4, limiter.trackedCount())
        assertFalse(limiter.containsTracked(0L))
        assertTrue(limiter.containsTracked(4L))
    }

    @Test
    fun removals_boundedToTracked() {
        assertFalse(limiter.allowRemove(42L))
        nowMs += 2_000
        limiter.evaluatePost(42L, payload(key = "rm"))
        assertTrue(limiter.allowRemove(42L))
    }
}
