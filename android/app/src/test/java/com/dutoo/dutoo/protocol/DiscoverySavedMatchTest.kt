package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DiscoverySavedMatchTest {
    @Test
    fun matchesTxtIdToHostFingerprintNotRandomHostId() {
        val (priv, pub) = PairingCrypto.generateEphemeral()
        assertEquals(32, priv.size)
        val fingerprint = PairingCrypto.hostFingerprint(pub)
        assertEquals(16, fingerprint.size)
        val fpHex = fingerprint.joinToString("") { "%02x".format(it) }
        val randomHostId = ByteArray(16) { 0x11 }
        val pinned = listOf(
            SavedHost(
                hostId = randomHostId,
                hostPub = pub,
                hostName = "Mostafas-MacBook"
            )
        )
        val pinnedFps = DiscoverySavedMatch.pinnedFingerprintSet(pinned)
        assertTrue(pinnedFps.contains(fpHex))
        assertFalse(
            pinnedFps.contains(randomHostId.joinToString("") { "%02x".format(it) })
        )

        val saved = DiscoveredHost(
            displayName = "Mostafas-MacBook",
            host = "10.0.0.5",
            port = 7100,
            hostIdHex = fpHex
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
            hostIdHex = randomHostId.joinToString("") { "%02x".format(it) }
        )
        assertTrue(DiscoverySavedMatch.isSaved(saved, pinnedFps))
        assertFalse(DiscoverySavedMatch.isSaved(nameOnly, pinnedFps))
        assertFalse(DiscoverySavedMatch.isSaved(wrongId, pinnedFps))
    }
}
