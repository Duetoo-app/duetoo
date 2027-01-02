package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CursorPlaneProtocolTest {
    @Test
    fun roundTripMatchesBinarySpec() {
        val pkt = CursorPlaneProtocol.Packet(
            visible = true,
            shape = CursorPlaneProtocol.Shape.I_BEAM,
            normX = 0.5f,
            normY = 0.25f,
            seq = 1234L
        )
        val encoded = CursorPlaneProtocol.encode(pkt)
        assertEquals(CursorPlaneProtocol.PACKET_SIZE, encoded.size)

        val decoded = CursorPlaneProtocol.decode(encoded)
        assertNotNull(decoded)
        assertEquals(true, decoded?.visible)
        assertEquals(CursorPlaneProtocol.Shape.I_BEAM, decoded?.shape)
        assertEquals(1234L, decoded?.seq)
        assertEquals(0.5f, decoded!!.normX, 0.0005f)
        assertEquals(0.25f, decoded.normY, 0.0005f)
    }

    @Test
    fun rejectsInvalidMagicAndChecksSequenceOrder() {
        assertNull(CursorPlaneProtocol.decode(byteArrayOf(1, 2, 3)))
        assertTrue(CursorPlaneProtocol.isNewer(10L, 9L))
        assertFalse(CursorPlaneProtocol.isNewer(9L, 10L))
        assertFalse(CursorPlaneProtocol.isNewer(10L, 10L))
    }
}
