package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-03: fragmenter half (sizes and empty AU). */
class CastFrameFragmenterTest {
    @Test
    fun fragmenterSizes() {
        assertEquals(
            1,
            CastFrameFragmenter.fragments(
                configSeq = 1,
                frameSeq = 0,
                ptsMs = 0,
                isKey = true,
                accessUnit = byteArrayOf(1)
            )?.size
        )
        assertEquals(
            1,
            CastFrameFragmenter.fragments(
                configSeq = 1,
                frameSeq = 0,
                ptsMs = 0,
                isKey = true,
                accessUnit = ByteArray(16_384)
            )?.size
        )
        assertEquals(
            2,
            CastFrameFragmenter.fragments(
                configSeq = 1,
                frameSeq = 0,
                ptsMs = 0,
                isKey = true,
                accessUnit = ByteArray(16_385)
            )?.size
        )
        assertNull(
            CastFrameFragmenter.fragments(
                configSeq = 1,
                frameSeq = 0,
                ptsMs = 0,
                isKey = true,
                accessUnit = ByteArray(2_000_001)
            )
        )
    }

    @Test
    fun emptyAccessUnitIsSingleLastFragment() {
        val parts = CastFrameFragmenter.fragments(
            configSeq = 1,
            frameSeq = 0,
            ptsMs = 0,
            isKey = true,
            accessUnit = ByteArray(0)
        )
        assertNotNull(parts)
        assertEquals(1, parts!!.size)
        assertEquals(0, parts[0].first.fragIndex)
        assertTrue(parts[0].first.isKey)
        assertTrue(parts[0].first.isLast)
        assertEquals(0, parts[0].second.size)
    }

    @Test
    fun exactlyTwoMillionYieldsOneHundredTwentyThreeFragments() {
        val parts = CastFrameFragmenter.fragments(
            configSeq = 1,
            frameSeq = 0,
            ptsMs = 5,
            isKey = true,
            accessUnit = ByteArray(2_000_000)
        )
        assertNotNull(parts)
        assertEquals(123, parts!!.size)
        assertTrue(parts.first().first.isKey)
        assertTrue(parts.last().first.isLast)
        assertFalseLastOnPrefix(parts)
        val total = parts.sumOf { it.second.size }
        assertEquals(2_000_000, total)
    }

    private fun assertFalseLastOnPrefix(
        parts: List<Pair<CastFrameHeader, ByteArray>>
    ) {
        for (i in 0 until parts.lastIndex) {
            assertEquals(false, parts[i].first.isLast)
            assertEquals(i, parts[i].first.fragIndex)
        }
        assertEquals(parts.lastIndex, parts.last().first.fragIndex)
    }
}
