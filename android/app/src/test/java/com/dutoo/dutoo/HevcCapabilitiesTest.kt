package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HevcCapabilitiesTest {
    @Test
    fun helloProfile_whenAvailable() {
        val profile = HevcCapabilities.helloProfileOrNull(true)
        assertEquals(StreamCodecIds.HEVC_PROFILE_IDC, profile!!.profile)
        assertEquals(1, profile.level)
    }

    @Test
    fun helloProfile_whenUnavailable() {
        assertNull(HevcCapabilities.helloProfileOrNull(false))
    }
}
