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
    fun animationPlaysThroughHoldOnlyNotFullLoop() {
        // Full GIF is 2500 ms / 100 frames; home plays only through stop frame.
        assertEquals(2500, AnimationPlayback.TOTAL_DURATION_MS)
        assertEquals(100, AnimationPlayback.TOTAL_FRAMES)
        assertEquals(2130, AnimationPlayback.PLAYBACK_END_MS)
        assertEquals(85, AnimationPlayback.frameCountThroughStop)
        assertEquals(1, BrandLockup.playCount)
    }
}
