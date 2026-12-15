package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DiscoveredHostTest {
    @Test
    fun displayName_prefersDnThenInstanceThenEndpoint() {
        assertEquals(
            "From TXT",
            DiscoveredHost.displayName(
                mapOf("dn" to "From TXT", "v" to "1"),
                "Instance",
                "10.0.0.1:7100"
            )
        )
        assertEquals(
            "Instance",
            DiscoveredHost.displayName(
                mapOf("v" to "1"),
                "Instance",
                "10.0.0.1:7100"
            )
        )
        assertEquals(
            "10.0.0.1:7100",
            DiscoveredHost.displayName(
                emptyMap(),
                "  ",
                "10.0.0.1:7100"
            )
        )
    }

    @Test
    fun fromResolved_parsesTxt() {
        val host = DiscoveredHost.fromResolved(
            host = "192.168.1.20",
            port = 7100,
            instanceName = "Duetoo",
            txt = mapOf(
                "dn" to "Mostafa MacBook",
                "id" to "0123456789ABCDEF0123456789ABCDEF",
                "v" to "1"
            )
        )
        assertEquals("Mostafa MacBook", host.displayName)
        assertEquals("192.168.1.20:7100", host.endpoint)
        assertEquals("0123456789abcdef0123456789abcdef", host.hostIdHex)
        assertEquals(1, host.txtVersion)
    }

    @Test
    fun fromResolved_missingTxt_fallsBack() {
        val host = DiscoveredHost.fromResolved(
            host = "10.0.0.2",
            port = 7100,
            instanceName = "Kitchen Mac",
            txt = emptyMap()
        )
        assertEquals("Kitchen Mac", host.displayName)
        assertNull(host.hostIdHex)
        assertNull(host.txtVersion)
    }

    @Test
    fun uniqueSorted_dedupesAndSortsByName() {
        val a = DiscoveredHost("Zebra", "1.1.1.1", 7100)
        val b = DiscoveredHost("Apple", "2.2.2.2", 7100)
        val dup = DiscoveredHost("Zebra-copy", "1.1.1.1", 7100)
        val sorted = DiscoveredHost.uniqueSorted(listOf(a, b, dup))
        assertEquals(listOf("Apple", "Zebra"), sorted.map { it.displayName })
    }

    @Test
    fun attributesToTxt_decodesUtf8() {
        val txt = DiscoveredHost.attributesToTxt(
            mapOf("dn" to "Café".toByteArray(Charsets.UTF_8))
        )
        assertEquals("Café", txt["dn"])
    }
}
