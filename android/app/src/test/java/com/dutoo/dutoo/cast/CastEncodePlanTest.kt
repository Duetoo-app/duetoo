package com.dutoo.dutoo.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/** T-24-06 — size scaling and alignment. */
class CastEncodePlanTest {

    @Test
    fun phonePortraitMatchesSpecExample() {
        val plan = CastEncodePlan.plan(
            screenWidth = 1080,
            screenHeight = 2400,
            macMaxPixels = CastEncodePlan.DEFAULT_PIXEL_CAP,
            phoneMaxPixels = CastEncodePlan.DEFAULT_PIXEL_CAP,
            alignment = 16
        )
        assertEquals(960, plan.size.width)
        assertEquals(2144, plan.size.height)
        assertTrue(plan.size.pixels <= CastEncodePlan.DEFAULT_PIXEL_CAP)
    }

    @Test
    fun tabletLandscapeStaysUnderCapAndPreservesAspect() {
        val plan = CastEncodePlan.plan(
            screenWidth = 2000,
            screenHeight = 1200,
            macMaxPixels = CastEncodePlan.DEFAULT_PIXEL_CAP,
            phoneMaxPixels = CastEncodePlan.DEFAULT_PIXEL_CAP,
            alignment = 16
        )
        assertTrue(plan.size.pixels <= CastEncodePlan.DEFAULT_PIXEL_CAP)
        assertEquals(0, plan.size.width % 16)
        assertEquals(0, plan.size.height % 16)
        val srcAspect = 2000.0 / 1200.0
        val outAspect = plan.size.width.toDouble() / plan.size.height
        val step = 16.0 / plan.size.height
        assertTrue(abs(srcAspect - outAspect) <= step + 1e-6)
    }

    @Test
    fun oddSizesAlignDown() {
        val plan = CastEncodePlan.plan(
            screenWidth = 1001,
            screenHeight = 501,
            macMaxPixels = 10_000_000,
            phoneMaxPixels = 10_000_000,
            alignment = 16
        )
        assertEquals(992, plan.size.width)
        assertEquals(496, plan.size.height)
    }

    @Test
    fun tinySizesStillMeetAlignmentFloor() {
        val plan = CastEncodePlan.plan(
            screenWidth = 10,
            screenHeight = 10,
            macMaxPixels = 100,
            phoneMaxPixels = 100,
            alignment = 16
        )
        assertEquals(16, plan.size.width)
        assertEquals(16, plan.size.height)
    }

    @Test
    fun phoneCapWinsOverAbsoluteDefault() {
        val plan = CastEncodePlan.plan(
            screenWidth = 1080,
            screenHeight = 2400,
            macMaxPixels = 5_000_000,
            phoneMaxPixels = 500_000,
            alignment = 16
        )
        assertTrue(plan.size.pixels <= 500_000)
    }

    @Test
    fun alignmentTwoAccepted() {
        val plan = CastEncodePlan.plan(
            screenWidth = 101,
            screenHeight = 51,
            macMaxPixels = 10_000,
            phoneMaxPixels = 10_000,
            alignment = 2
        )
        assertEquals(0, plan.size.width % 2)
        assertEquals(0, plan.size.height % 2)
    }

    @Test
    fun rescaleTargetBpsByPixelRatio() {
        val scaled = CastEncodePlan.rescaleTargetBps(
            macTargetBps = 6_000_000,
            requestPixels = 2_000_000,
            encodePixels = 1_000_000
        )
        assertEquals(3_000_000, scaled)
    }
}
