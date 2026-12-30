package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-02: TLV encode/decode and listing rules. */
class ReverseCastCapabilityTest {
    @Test
    fun phoneParamsRoundTripAndSize() {
        val params = ReverseCastCapability.PhoneParams(
            codecMask = 0x03,
            maxPixels = 2_073_600,
            maxFps = 30,
            flags = ReverseCastCapability.PHONE_SINGLE_APP_CAPABLE
        )
        val encoded = params.encode()
        assertEquals(15, encoded.size)
        assertEquals(
            params,
            ReverseCastCapability.PhoneParams.decode(encoded)
        )
        assertTrue(params.supportsAvc)
        assertTrue(params.supportsHevc)
        assertTrue(params.singleAppCapable)
    }

    @Test
    fun hostParamsRoundTripAndSize() {
        val params = ReverseCastCapability.HostParams(
            decodeCodecMask = 0x01,
            maxPixels = 2_073_600,
            streamWindowKiB = 512,
            maxViewers = 2
        )
        val encoded = params.encode()
        assertEquals(16, encoded.size)
        assertEquals(
            params,
            ReverseCastCapability.HostParams.decode(encoded)
        )
    }

    @Test
    fun unknownTlvIgnoredMissingMandatoryDisables() {
        val phone = ReverseCastCapability.PhoneParams(
            codecMask = 1,
            maxPixels = 100,
            maxFps = 30
        ).encode() + byteArrayOf(0x7F, 2, 0xAA.toByte(), 0xBB.toByte())
        assertNotNull(ReverseCastCapability.PhoneParams.decode(phone))

        // Drop maxFps TLV → disabled.
        val incomplete = byteArrayOf(
            0x01, 1, 1,
            0x02, 4, 0, 0, 0, 100,
            0x04, 1, 0
        )
        assertNull(ReverseCastCapability.PhoneParams.decode(incomplete))
    }

    @Test
    fun paramLenMustNotExceedSixteen() {
        val params = ReverseCastCapability.PhoneParams(
            codecMask = 1,
            maxPixels = 1,
            maxFps = 30
        )
        assertTrue(params.encode().size <= CapabilityEntry.MAX_PARAMS)
        assertTrue(
            ReverseCastCapability.HostParams(
                decodeCodecMask = 1,
                maxPixels = 1
            ).encode().size <= CapabilityEntry.MAX_PARAMS
        )
    }

    @Test
    fun phoneNotListedBelowApi29OrWithoutEncoder() {
        val params = ReverseCastCapability.PhoneParams(
            codecMask = 1,
            maxPixels = 1000,
            maxFps = 30
        )
        assertNull(
            ReverseCastCapability.phoneEntry(
                apiLevel = 28,
                params = params,
                sharingEnabled = true
            )
        )
        assertNull(
            ReverseCastCapability.phoneEntry(
                apiLevel = 31,
                params = null,
                sharingEnabled = true
            )
        )
        assertNull(
            ReverseCastCapability.phoneEntry(
                apiLevel = 31,
                params = ReverseCastCapability.PhoneParams(
                    codecMask = 0,
                    maxPixels = 1000,
                    maxFps = 30
                ),
                sharingEnabled = true
            )
        )
        assertNull(
            ReverseCastCapability.phoneEntry(
                apiLevel = 31,
                params = params,
                sharingEnabled = false
            )
        )
        val entry = ReverseCastCapability.phoneEntry(
            apiLevel = 29,
            params = params,
            sharingEnabled = true
        )
        assertEquals(CapabilityRoles.SEND, entry?.roles)
        assertEquals(0x0030, entry?.id)
    }

    @Test
    fun hostListsReceiveOnly() {
        val entry = ReverseCastCapability.hostEntry(
            ReverseCastCapability.HostParams(
                decodeCodecMask = 1,
                maxPixels = 2_073_600
            )
        )
        assertEquals(CapabilityRoles.RECEIVE, entry?.roles)
        val descriptor = ReverseCastCapability.hostDescriptor(
            ReverseCastCapability.HostParams(
                decodeCodecMask = 3,
                maxPixels = 2_073_600
            )
        )
        assertEquals(ControlPriority.REALTIME, descriptor?.priority)
        assertEquals(CapabilityRoles.RECEIVE, descriptor?.roles)
    }

    @Test
    fun wantsRealtimeBitIsNotRequired() {
        // Decision-sheet §4 item 3: bit0 wantsRealtime is dead.
        val params = ReverseCastCapability.PhoneParams(
            codecMask = 1,
            maxPixels = 100,
            maxFps = 30,
            flags = 0
        )
        assertNotNull(
            ReverseCastCapability.PhoneParams.decode(params.encode())
        )
        assertFalse(params.singleAppCapable)
    }
}
