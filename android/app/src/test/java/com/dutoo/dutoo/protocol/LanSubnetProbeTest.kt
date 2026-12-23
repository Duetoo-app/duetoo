package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LanSubnetProbeTest {
    @Test
    fun ipv4Prefix_parsesValidAddress() {
        assertEquals("192.168.1.", LanSubnetProbe.ipv4Prefix("192.168.1.24"))
    }

    @Test
    fun ipv4Prefix_rejectsInvalidAndLoopback() {
        assertNull(LanSubnetProbe.ipv4Prefix(null))
        assertNull(LanSubnetProbe.ipv4Prefix(""))
        assertNull(LanSubnetProbe.ipv4Prefix("127.0.0.1"))
        assertNull(LanSubnetProbe.ipv4Prefix("999.1.1.1"))
        assertNull(LanSubnetProbe.ipv4Prefix("fe80::1"))
    }

    @Test
    fun candidates_excludesSelfAndHas253Hosts() {
        val list = LanSubnetProbe.candidates("192.168.1.24")
        assertEquals(253, list.size)
        assertFalse(list.contains("192.168.1.24"))
        assertTrue(list.contains("192.168.1.6"))
    }

    @Test
    fun toDiscoveredHost_enrichesFromPinnedHost() {
        val hostId = byteArrayOf(0x0a, 0x0b, 0x0c)
        val pinned = listOf(
            SavedHost(
                hostId = hostId,
                hostPub = byteArrayOf(1, 2, 3),
                hostName = "Mostafa Mac",
                lastAddress = "192.168.1.6:7100",
                lastTransport = HostTransport.WIFI,
                lastConnectedAt = 1L
            )
        )
        val found = LanSubnetProbe.toDiscoveredHost("192.168.1.6", 7100, pinned)
        assertEquals("Mostafa Mac", found.displayName)
        assertEquals("0a0b0c", found.hostIdHex)
        assertEquals("192.168.1.6:7100", found.endpoint)
    }

    @Test
    fun toDiscoveredHost_usesFallbackLabelWhenUnknown() {
        val found = LanSubnetProbe.toDiscoveredHost("192.168.1.6", 7100, emptyList())
        assertEquals("Mac on Wi-Fi (192.168.1.6)", found.displayName)
        assertNull(found.hostIdHex)
    }
}
