package com.dutoo.dutoo.protocol

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DiscoverySavedMatchTest {
    @Test
    fun matchesOnlyWhenTxtIdEqualsPinnedFingerprint() {
        val pinned = setOf("aabbccddeeff00112233445566778899")
        val saved = DiscoveredHost(
            displayName = "Mostafas-MacBook",
            host = "10.0.0.5",
            port = 7100,
            hostIdHex = "aabbccddeeff00112233445566778899"
        )
        val nameOnly = DiscoveredHost(
            displayName = "Mostafas-MacBook",
            host = "10.0.0.6",
            port = 7100,
            hostIdHex = null
        )
        val wrongId = DiscoveredHost(
            displayName = "Mostafas-MacBook",
            host = "10.0.0.7",
            port = 7100,
            hostIdHex = "00000000000000000000000000000000"
        )
        assertTrue(DiscoverySavedMatch.isSaved(saved, pinned))
        assertFalse(DiscoverySavedMatch.isSaved(nameOnly, pinned))
        assertFalse(DiscoverySavedMatch.isSaved(wrongId, pinned))
    }
}
