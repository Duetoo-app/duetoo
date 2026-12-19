package com.dutoo.dutoo.notifications

import org.junit.Assert.assertEquals
import org.junit.Test

/** T-23-20 */
class OemBackgroundGuideTest {
    @Test
    fun knownManufacturers() {
        assertEquals(OemBackgroundGuide.HUAWEI, OemBackgroundGuide.guideKey("HUAWEI", "HUAWEI"))
        assertEquals(OemBackgroundGuide.HUAWEI, OemBackgroundGuide.guideKey("HONOR", null))
        assertEquals(OemBackgroundGuide.COLOR_OS, OemBackgroundGuide.guideKey("realme", "realme"))
        assertEquals(OemBackgroundGuide.COLOR_OS, OemBackgroundGuide.guideKey("OPPO", "OPPO"))
        assertEquals(OemBackgroundGuide.MIUI, OemBackgroundGuide.guideKey("Xiaomi", "Redmi"))
        assertEquals(OemBackgroundGuide.SAMSUNG, OemBackgroundGuide.guideKey("samsung", "samsung"))
        assertEquals(OemBackgroundGuide.VIVO, OemBackgroundGuide.guideKey("vivo", "iqoo"))
    }

    @Test
    fun unknown_fallsBackToGeneric() {
        assertEquals(OemBackgroundGuide.GENERIC, OemBackgroundGuide.guideKey(null, null))
        assertEquals(OemBackgroundGuide.GENERIC, OemBackgroundGuide.guideKey("Google", "google"))
        assertEquals(OemBackgroundGuide.GENERIC, OemBackgroundGuide.guideKey("", "  "))
    }
}
