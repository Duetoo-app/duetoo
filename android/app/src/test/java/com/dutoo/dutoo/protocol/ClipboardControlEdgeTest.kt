package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class ClipboardControlEdgeTest {
    @Test
    fun installRegistersHandlerAndPolicy() {
        val consent = InMemoryClipboardConsentStore()
        val host = byteArrayOf(1, 2, 3, 4)
        val (handlers, registry) = ClipboardControl.install(
            consent = consent,
            isPinned = { it.contentEquals(host) }
        )
        val shared = ClipboardControl.sharedHandler
        assertNotNull(shared)
        assertTrue(handlers.any { it === shared })
        assertSame(shared, ClipboardControl.sharedHandler)
        assertTrue(
            registry.allows(
                ControlCapabilityId.CLIPBOARD,
                ControlPolicyDirection.OUTBOUND,
                host,
                DevicePermission.CONTROL
            )
        )
    }

    @Test
    fun clipboardStateBitsPackingAndDecodeEdgeCases() {
        assertEquals(0, ClipboardStateBits.packing(sending = false, accepting = false))
        assertEquals(ClipboardStateBits.SENDING, ClipboardStateBits.packing(sending = true, accepting = false))
        assertEquals(ClipboardStateBits.ACCEPTING, ClipboardStateBits.packing(sending = false, accepting = true))
        assertEquals(
            ClipboardStateBits.SENDING or ClipboardStateBits.ACCEPTING,
            ClipboardStateBits.packing(sending = true, accepting = true)
        )

        assertNull(ClipboardMessages.decodeText(ByteArray(8)))
        assertNull(ClipboardMessages.decodeResult(ByteArray(8)))
    }
}
