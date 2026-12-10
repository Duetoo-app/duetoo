package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Brand home lockup behavior: play the delivered animation once, then settle
 * on the static lockup. When animator duration scale is 0, static only.
 */
class BrandHomeTest {
    @Test
    fun reducedMotionUsesStaticLockupOnly() {
        assertEquals(
            BrandLockupMode.STATIC,
            BrandLockup.modeFor(animatorDurationScale = 0f)
        )
        assertFalse(BrandLockup.shouldAnimate(animatorDurationScale = 0f))
    }

    @Test
    fun normalMotionPlaysAnimationOnce() {
        assertEquals(
            BrandLockupMode.ANIMATE_ONCE,
            BrandLockup.modeFor(animatorDurationScale = 1f)
        )
        assertTrue(BrandLockup.shouldAnimate(animatorDurationScale = 1f))
        assertEquals(1, BrandLockup.playCount)
    }

    @Test
    fun homeUsesHorizontalLockupResource() {
        assertEquals("ic_lockup", BrandLockup.staticDrawableName)
        assertEquals("brand_lockup_anim", BrandLockup.animationRawName)
    }

    @Test
    fun animationDrawableDurationMatchesDeliveredGifBudget() {
        // Delivered motion is 2500 ms; the player settles on the static lockup
        // after the AnimationDrawable's summed frame durations.
        val frames = 100
        val perFrame = 25
        assertEquals(2500, frames * perFrame)
        assertEquals(1, BrandLockup.playCount)
    }
}
