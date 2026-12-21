package com.dutoo.dutoo.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-11 — 250 ms debounce and visibility. */
class CastRotationPolicyTest {

    @Test
    fun debounce250MsThenReconfigure() {
        val policy = CastRotationPolicy()
        policy.seed(1080, 2400, 0)
        val pending = policy.onGeometry(2400, 1080, 90, nowMs = 0L)
        assertTrue(pending is CastRotationPolicy.Decision.Pending)
        val tooSoon = policy.tick(100L)
        assertTrue(tooSoon is CastRotationPolicy.Decision.Pending)
        val done = policy.tick(250L)
        val re = done as CastRotationPolicy.Decision.Reconfigure
        assertEquals(2400, re.size.width)
        assertEquals(1080, re.size.height)
        assertEquals(90, re.rotationDegrees)
    }

    @Test
    fun noOpIgnored() {
        val policy = CastRotationPolicy()
        policy.seed(1080, 2400, 0)
        assertEquals(
            CastRotationPolicy.Decision.Ignore,
            policy.onGeometry(1080, 2400, 0, nowMs = 0L)
        )
    }

    @Test
    fun resizeStormKeepsLatest() {
        val policy = CastRotationPolicy()
        policy.seed(100, 200, 0)
        policy.onGeometry(110, 200, 0, 0L)
        policy.onGeometry(120, 200, 0, 50L)
        policy.onGeometry(130, 200, 0, 100L)
        val done = policy.tick(250L) as CastRotationPolicy.Decision.Reconfigure
        assertEquals(130, done.size.width)
    }

    @Test
    fun singleAppHiddenAndVisible() {
        val policy = CastRotationPolicy()
        val hidden = policy.onContentVisibility(visible = false)
        assertEquals(
            CastRotationPolicy.Decision.ContentHidden(true),
            hidden
        )
        assertEquals(
            CastRotationPolicy.Decision.Ignore,
            policy.onContentVisibility(visible = false)
        )
        val shown = policy.onContentVisibility(visible = true)
        assertEquals(
            CastRotationPolicy.Decision.ContentHidden(false),
            shown
        )
    }
}
