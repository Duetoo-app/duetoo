package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class VideoLayoutSharpnessTest {
    @Test
    fun oneToOne_whenVideoEqualsViewAspectAndFits() {
        val fit = VideoLayout.fit(2800, 1752, 2800, 1752)
        assertEquals(FittedVideo(0, 0, 2800, 1752), fit)
    }

    @Test
    fun oneToOne_centeredWhenVideoSmallerSameAspect_noIntegerFactor() {
        // 1600×800 in 2000×1000: integer factor would be 1 only → 1:1 centered.
        val fit = VideoLayout.fit(2000, 1000, 1600, 800)
        assertEquals(FittedVideo(200, 100, 1600, 800), fit)
    }

    @Test
    fun integerScale_whenFactorAtLeastTwo() {
        val fit = VideoLayout.fit(1920, 1080, 960, 540)
        assertEquals(FittedVideo(0, 0, 1920, 1080), fit)
    }

    @Test
    fun letterbox_whenAspectDiffers() {
        val fit = VideoLayout.fit(2000, 1000, 1600, 1000)
        // video wider relative? 1600/1000 vs 2000/1000 → letterbox height
        assertEquals(1000, fit.height)
        assertEquals(1600, fit.width)
        assertEquals(200, fit.left)
        assertEquals(0, fit.top)
    }

    @Test
    fun preferOneToOne_rejectsWhenVideoLarger() {
        assertNull(VideoLayout.preferOneToOne(1000, 1000, 1600, 1600))
    }
}
