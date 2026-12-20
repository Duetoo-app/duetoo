package com.dutoo.dutoo.cast

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-07 — fallback ladder. */
class CastEncoderTuningTest {

    private fun request(
        api: Int = 34,
        cbr: Boolean = true,
        name: String = "",
        skips: List<CastEncoderTuning.VendorSkip> = emptyList()
    ) = CastEncoderTuning.Request(
        width = 960,
        height = 2144,
        fps = 30,
        bitrateBps = 6_000_000,
        apiLevel = api,
        alignment = 16,
        cbrSupported = cbr,
        vendorSkips = skips,
        encoderName = name
    )

    @Test
    fun ladderOrderAndSoftwareLast() {
        val ladder = CastEncoderTuning.ladder(request())
        assertEquals(listOf(1, 2, 3, 4, 5, 6), ladder.map { it.rung })
        assertTrue(ladder.last().softwareCapped)
        assertFalse(ladder.last().hardwarePreferred)
        assertTrue(
            maxOf(ladder.last().width, ladder.last().height)
                <= CastEncoderTuning.SOFTWARE_LONG_EDGE
        )
        assertTrue(
            ladder.last().fps <= CastEncoderTuning.SOFTWARE_MAX_FPS
        )
        assertTrue(CastEncoderTuning.exhausted())
    }

    @Test
    fun apiDependentKeys() {
        val api28 = CastEncoderTuning.ladder(request(api = 28)).first()
        assertFalse(api28.includeLatencyKeys)
        assertFalse(api28.includeMaxBFrames)
        assertFalse(api28.prependHeaderToSync)

        val api29 = CastEncoderTuning.ladder(request(api = 29)).first()
        assertFalse(api29.includeLatencyKeys)
        assertTrue(api29.includeMaxBFrames)
        assertTrue(api29.prependHeaderToSync)

        val api30 = CastEncoderTuning.ladder(request(api = 30)).first()
        assertTrue(api30.includeLatencyKeys)
    }

    @Test
    fun rungTwoDropsLatencyKeys() {
        val rung2 = CastEncoderTuning.ladder(request())
            .first { it.rung == 2 }
        assertFalse(rung2.includeLatencyKeys)
        assertFalse(rung2.includeMaxBFrames)
    }

    @Test
    fun rungFourForcesVbr() {
        val rung4 = CastEncoderTuning.ladder(request())
            .first { it.rung == 4 }
        assertEquals(
            CastEncoderTuning.BitrateMode.VBR,
            rung4.bitrateMode
        )
    }

    @Test
    fun vendorTableSkipsRungs() {
        val ladder = CastEncoderTuning.ladder(
            request(
                name = "OMX.hisi.video.encoder.avc",
                skips = listOf(
                    CastEncoderTuning.VendorSkip(
                        encoderNameContains = "hisi",
                        skipRungs = setOf(1, 2)
                    )
                )
            )
        )
        assertEquals(listOf(3, 4, 5, 6), ladder.map { it.rung })
    }

    @Test
    fun noCbrStartsOnVbr() {
        val first = CastEncoderTuning.ladder(request(cbr = false)).first()
        assertEquals(
            CastEncoderTuning.BitrateMode.VBR,
            first.bitrateMode
        )
    }
}
