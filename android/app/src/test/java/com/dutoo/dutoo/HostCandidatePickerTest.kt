package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.DiscoveredHost
import com.dutoo.dutoo.protocol.HostTransport
import com.dutoo.dutoo.protocol.PairingCrypto
import com.dutoo.dutoo.protocol.SavedHost
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-K3 — fingerprint only, latest lastConnectedAt, USB excluded, IPv4. */
class HostCandidatePickerTest {
    private val pubA = PairingCrypto.generateEphemeral().second
    private val pubB = PairingCrypto.generateEphemeral().second
    private val idA = ByteArray(16) { 1 }
    private val idB = ByteArray(16) { 2 }

    private fun fp(pub: ByteArray): String =
        PairingCrypto.hostFingerprint(pub).joinToString("") { "%02x".format(it) }

    @Test
    fun matchesByFingerprintNotName() {
        val pinned = listOf(
            SavedHost(idA, pubA, "Office", lastConnectedAt = 10L)
        )
        val discovered = listOf(
            DiscoveredHost(
                displayName = "Office",
                host = "10.0.0.1",
                port = 7100,
                hostIdHex = "deadbeef"
            ),
            DiscoveredHost(
                displayName = "Other",
                host = "10.0.0.2",
                port = 7100,
                hostIdHex = fp(pubA)
            )
        )
        val pick = HostCandidatePicker.pick(pinned, discovered)!!
        assertEquals("10.0.0.2:7100", pick.endpoint)
        assertTrue(pick.hostId.contentEquals(idA))
    }

    @Test
    fun latestLastConnectedAtWins() {
        val pinned = listOf(
            SavedHost(idA, pubA, "A", lastConnectedAt = 1L),
            SavedHost(idB, pubB, "B", lastConnectedAt = 99L)
        )
        val discovered = listOf(
            DiscoveredHost("A", "10.0.0.1", 7100, fp(pubA)),
            DiscoveredHost("B", "10.0.0.2", 7100, fp(pubB))
        )
        assertEquals("10.0.0.2:7100", HostCandidatePicker.pick(pinned, discovered)!!.endpoint)
    }

    @Test
    fun tieYieldsNone() {
        val pinned = listOf(
            SavedHost(idA, pubA, "A", lastConnectedAt = 5L),
            SavedHost(idB, pubB, "B", lastConnectedAt = 5L)
        )
        val discovered = listOf(
            DiscoveredHost("A", "10.0.0.1", 7100, fp(pubA)),
            DiscoveredHost("B", "10.0.0.2", 7100, fp(pubB))
        )
        assertNull(HostCandidatePicker.pick(pinned, discovered))
    }

    @Test
    fun dropsIpv6Literals() {
        assertTrue(HostCandidatePicker.isConnectableAddress("192.168.1.1"))
        assertTrue(!HostCandidatePicker.isConnectableAddress("fe80::1"))
        assertTrue(!HostCandidatePicker.isConnectableAddress("2001:db8::1"))
    }

    @Test
    fun candidateEqualityUsesHostId() {
        val a = HostCandidatePicker.Candidate(idA, "A", "10.0.0.1:7100", fp(pubA))
        val b = HostCandidatePicker.Candidate(idA.copyOf(), "A", "10.0.0.1:7100", fp(pubA))
        assertEquals(a, b)
        assertEquals(a.hashCode(), b.hashCode())
    }

    @Test
    fun normalizeEndpointAddsDefaultPort() {
        assertEquals("10.0.0.1:7100", HostCandidatePicker.normalizeEndpoint("10.0.0.1"))
        assertEquals("10.0.0.1:7101", HostCandidatePicker.normalizeEndpoint("10.0.0.1:7101"))
        assertTrue(HostCandidatePicker.isLoopback("127.0.0.1:7100"))
    }

    @Test
    fun fastPathSkipsUsbAndLoopbackAndOtherNetwork() {
        val wifi = SavedHost(
            idA,
            pubA,
            "A",
            lastAddress = "10.0.0.5:7100",
            lastTransport = HostTransport.WIFI,
            lastConnectedAt = 10L
        )
        val usb = SavedHost(
            idB,
            pubB,
            "B",
            lastAddress = "127.0.0.1:7100",
            lastTransport = HostTransport.USB_CABLE,
            lastConnectedAt = 99L
        )
        assertNull(
            HostCandidatePicker.fastPathEndpoint(
                listOf(wifi, usb),
                currentNetworkId = "net-a",
                recordedNetworkId = "net-b"
            )
        )
        val pick = HostCandidatePicker.fastPathEndpoint(
            listOf(wifi, usb),
            currentNetworkId = "net-a",
            recordedNetworkId = "net-a"
        )!!
        assertEquals("10.0.0.5:7100", pick.endpoint)
        assertTrue(pick.hostId.contentEquals(idA))
    }
}
