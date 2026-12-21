package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AnnexBNalsTest {
    @Test
    fun nalRanges_findsTwoNals() {
        val data = byteArrayOf(
            0, 0, 0, 1, 7, 1, 2,
            0, 0, 0, 1, 8, 3
        )
        val ranges = AnnexBNals.nalRanges(data)
        assertEquals(2, ranges.size)
        assertEquals(0, ranges[0].start)
        assertEquals(7, ranges[0].end)
        assertEquals(7, ranges[1].start)
        assertEquals(data.size, ranges[1].end)
    }

    @Test
    fun forEachNal_reportsAvcTypes() {
        val data = byteArrayOf(0, 0, 0, 1, 7, 9, 0, 0, 0, 1, 8, 4)
        val types = mutableListOf<Int>()
        AnnexBNals.forEachNal(data) { _, avc, _ ->
            types.add(avc)
            true
        }
        assertEquals(listOf(7, 8), types)
    }

    @Test
    fun empty_whenNoStartCodes() {
        assertTrue(AnnexBNals.nalRanges(byteArrayOf(1, 2, 3)).isEmpty())
    }
}
