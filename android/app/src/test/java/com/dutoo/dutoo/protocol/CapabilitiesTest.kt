package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.AvcProfile
import com.dutoo.dutoo.Handshake
import com.dutoo.dutoo.HelloMessage
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CapabilitiesTest {
    private fun hello(vararg profiles: Pair<Int, Int>) = HelloMessage(
        version = 3,
        widthPx = 1280,
        heightPx = 800,
        densityDpi = 240,
        profiles = profiles.map { AvcProfile(it.first, it.second) }
    )

    @Test
    fun helloSentinelEncodesAndDecodesThroughTheWire() {
        val withControl = hello(100 to 31).let {
            it.copy(profiles = it.profiles + CapabilityGate.controlEntry())
        }
        assertEquals(AvcProfile(0x81, 1), CapabilityGate.controlEntry())

        val bytes = Handshake.encodeHello(withControl)

        assertEquals(0x81, bytes[bytes.size - 2].toInt() and 0xFF)
        assertEquals(1, CapabilityGate.helloControlRevision(withControl))
    }

    @Test
    fun helloWithoutSentinelIsGateAbsent() {
        assertNull(CapabilityGate.helloControlRevision(hello(100 to 31)))
    }

    @Test
    fun sentinelRevisionZeroIsAbsent() {
        assertNull(CapabilityGate.helloControlRevision(hello(77 to 40, 0x81 to 0)))
    }

    @Test
    fun fixtureHelloRowsMatchGate() {
        for (row in ControlVectors.rows("hello")) {
            val name = row.getString("name")
            val profiles = row.getJSONArray("profiles").let { arr ->
                (0 until arr.length()).map {
                    AvcProfile(arr.getJSONArray(it).getInt(0), arr.getJSONArray(it).getInt(1))
                }
            }
            val message = HelloMessage(3, 1280, 800, 240, profiles)
            val bytes = Handshake.encodeHello(message)
            assertArrayEquals(name, row.hex("helloHex"), bytes)
            val revision = if (row.isNull("controlRevision")) null else row.getInt("controlRevision")
            assertEquals(name, revision, CapabilityGate.helloControlRevision(message))
            val kind = if (row.getString("sessionKind") == "companion") {
                SessionKind.COMPANION
            } else {
                SessionKind.DISPLAY
            }
            assertEquals(name, kind, CapabilityGate.helloSessionKind(message))
            val avc = row.getJSONArray("avcProfiles").let { arr ->
                (0 until arr.length()).map {
                    AvcProfile(arr.getJSONArray(it).getInt(0), arr.getJSONArray(it).getInt(1))
                }
            }
            assertEquals(name, avc, CapabilityGate.avcProfiles(message))
        }
    }

    @Test
    fun sessionKindIsCompanionOnlyForLevelOne() {
        val cases = mapOf(
            1 to SessionKind.COMPANION,
            0 to SessionKind.DISPLAY,
            2 to SessionKind.DISPLAY,
            255 to SessionKind.DISPLAY
        )
        cases.forEach { (level, expected) ->
            val message = hello(100 to 31, 0x82 to level)
            assertEquals(expected, CapabilityGate.helloSessionKind(message))
        }
        assertEquals(SessionKind.DISPLAY, CapabilityGate.helloSessionKind(hello(100 to 31)))
    }

    @Test
    fun sessionKindIsIndependentOfControlSentinel() {
        val both = hello(100 to 31, 0x81 to 1, 0x82 to 1)
        assertEquals(1, CapabilityGate.helloControlRevision(both))
        assertEquals(SessionKind.COMPANION, CapabilityGate.helloSessionKind(both))
        assertNull(CapabilityGate.helloControlRevision(hello(100 to 31, 0x82 to 1)))
    }

    @Test
    fun avcProfilesStripEverySentinel() {
        val message = hello(100 to 31, 0x80 to 1, 0x81 to 1, 0x82 to 1, 0x83 to 1, 0xFF to 9)
        assertEquals(listOf(AvcProfile(100, 31)), CapabilityGate.avcProfiles(message))
    }

    @Test
    fun capsRoundTripMatchesFixtures() {
        for (row in ControlVectors.rows("capsValid")) {
            val name = row.getString("name")
            val decoded = CapsMessage.decode(row.hex("hex"))
            assertNotNull(name, decoded)
            val expected = row.getJSONArray("entries").objects().map {
                CapabilityEntry(
                    it.getInt("id"),
                    it.getInt("maxRevision"),
                    it.getInt("roles"),
                    it.hex("paramsHex")
                )
            }
            assertEquals(name, expected, decoded!!.entries)
            assertArrayEquals(name, row.hex("hex"), decoded.encode())
        }
    }

    @Test
    fun malformedCapsAreRejected() {
        for (row in ControlVectors.rows("capsMalformed")) {
            assertNull(row.getString("name"), CapsMessage.decode(row.hex("hex")))
        }
    }

    @Test
    fun encodeRefusesOutOfRangeEntries() {
        assertNull(CapsMessage(emptyList()).encode())
        assertNull(
            CapsMessage(listOf(CapabilityEntry(16, 1, CapabilityRoles.SEND, ByteArray(17)))).encode()
        )
        assertNull(
            CapsMessage(listOf(CapabilityEntry(16, 0, CapabilityRoles.SEND, ByteArray(0)))).encode()
        )
    }

    @Test
    fun coreParamsRoundTrip() {
        val params = ControlCoreParams(262_144, 131_072, 8)
        assertEquals(params, ControlCoreParams.DEFAULTS)
        assertEquals(9, params.encode().size)
        assertEquals(params, ControlCoreParams.decode(params.encode()))
        assertNull(ControlCoreParams.decode(ByteArray(8)))
    }

    @Test
    fun negotiationVectors() {
        for (row in ControlVectors.rows("negotiation")) {
            val name = row.getString("name")
            val local = CapsMessage.decode(row.hex("localHex"))!!
            val peer = CapsMessage.decode(row.hex("peerHex"))!!
            val result = CapabilityNegotiator.negotiate(local, peer)
            if (!row.isNull("failure")) {
                assertTrue(name, result is NegotiationResult.Failed)
                assertEquals(
                    name,
                    row.getString("failure"),
                    (result as NegotiationResult.Failed).reason.label
                )
                continue
            }
            val negotiation = (result as NegotiationResult.Ok).negotiation
            val expected = row.getJSONArray("negotiated").objects()
            assertEquals(name, expected.size, negotiation.capabilities.size)
            for (entry in expected) {
                val got = negotiation.capabilities.getValue(entry.getInt("id"))
                assertEquals(name, entry.getInt("revision"), got.revision)
                assertEquals(name, entry.getBoolean("canSend"), got.canSend)
                assertEquals(name, entry.getBoolean("canReceive"), got.canReceive)
                assertArrayEquals(name, entry.hex("peerParamsHex"), got.peerParams)
            }
        }
    }

    @Test
    fun negotiationIsSymmetricAcrossRoleSwap() {
        val a = CapsMessage(
            listOf(CapabilityEntry.core(), CapabilityEntry(0x30, 2, CapabilityRoles.SEND, byteArrayOf(1)))
        )
        val b = CapsMessage(
            listOf(CapabilityEntry.core(), CapabilityEntry(0x30, 1, CapabilityRoles.RECEIVE, byteArrayOf(2)))
        )
        val fromA = (CapabilityNegotiator.negotiate(a, b) as NegotiationResult.Ok)
            .negotiation.capabilities.getValue(0x30)
        val fromB = (CapabilityNegotiator.negotiate(b, a) as NegotiationResult.Ok)
            .negotiation.capabilities.getValue(0x30)
        assertEquals(1, fromA.revision)
        assertEquals(1, fromB.revision)
        assertTrue(fromA.canSend)
        assertFalse(fromA.canReceive)
        assertFalse(fromB.canSend)
        assertTrue(fromB.canReceive)
        assertArrayEquals(byteArrayOf(2), fromA.peerParams)
        assertArrayEquals(byteArrayOf(1), fromB.peerParams)
    }

    @Test
    fun usableMeansSendOrReceive() {
        assertFalse(NegotiatedCapability(1, 1, false, false, ByteArray(0)).isUsable)
        assertTrue(NegotiatedCapability(1, 1, false, true, ByteArray(0)).isUsable)
    }

    @Test
    fun registryIdsMatchSiblingSpecs() {
        assertEquals(0x0001, ControlCapabilityId.CORE)
        assertEquals(0x0010, ControlCapabilityId.FILE_TRANSFER)
        assertEquals(0x0011, ControlCapabilityId.CLIPBOARD)
        assertEquals(0x0020, ControlCapabilityId.NOTIFICATIONS)
        assertEquals(0x0030, ControlCapabilityId.REVERSE_CAST)
        assertEquals(0xFF01, ControlCapabilityId.DEBUG_SINK)
        assertEquals(0x000E, ControlErrorCode.STREAM_CLOSED)
        assertEquals(0x0004, ControlErrorCode.NOT_PERMITTED)
    }

    @Test
    fun negotiationRoundTripsThroughEncodedCaps() {
        val caps = CapsMessage(listOf(CapabilityEntry.core(), CapabilityEntry(0x11, 1, 3, ByteArray(0))))
        val decoded = CapsMessage.decode(caps.encode()!!)
        assertEquals(caps, decoded)
    }

    @Test
    fun entriesWithEqualContentAreEqualAndHashAlike() {
        val a = CapabilityEntry(16, 1, 3, byteArrayOf(1, 2))
        val b = CapabilityEntry(16, 1, 3, byteArrayOf(1, 2))
        assertEquals(a, b)
        assertEquals(a.hashCode(), b.hashCode())
        assertFalse(a == CapabilityEntry(16, 1, 3, byteArrayOf(1, 3)))
        assertFalse(a.equals("not an entry"))
    }
}
