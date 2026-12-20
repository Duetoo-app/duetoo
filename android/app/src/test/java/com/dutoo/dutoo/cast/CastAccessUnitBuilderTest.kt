package com.dutoo.dutoo.cast

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CastAccessUnitBuilderTest {

    @Test
    fun prependsCachedCsdToKeyFrames() {
        val builder = CastAccessUnitBuilder()
        val csd = byteArrayOf(0, 0, 0, 1, 0x67, 1, 2)
        val slice = byteArrayOf(0, 0, 0, 1, 0x65, 9)
        builder.onCodecConfig(csd)
        assertArrayEquals(
            csd + slice,
            builder.build(isKey = true, encoded = slice)
        )
        assertArrayEquals(
            slice,
            builder.build(isKey = false, encoded = slice)
        )
    }

    @Test
    fun doesNotDoublePrependWhenAlreadyPresent() {
        val builder = CastAccessUnitBuilder()
        val csd = byteArrayOf(0, 0, 0, 1, 0x67)
        val full = csd + byteArrayOf(0, 0, 0, 1, 0x65)
        builder.onCodecConfig(csd)
        assertArrayEquals(full, builder.build(true, full))
    }

    @Test
    fun clearDropsConfig() {
        val builder = CastAccessUnitBuilder()
        builder.onCodecConfig(byteArrayOf(1, 2))
        builder.clear()
        assertNull(builder.configBytes())
    }
}
