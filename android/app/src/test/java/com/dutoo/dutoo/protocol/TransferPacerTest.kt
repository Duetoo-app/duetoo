package com.dutoo.dutoo.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TransferPacerTest {
    @Test
    fun healthyAllowsSend() {
        var pacer = TransferPacer()
        assertTrue(pacer.allowSend(0, false))
    }

    @Test
    fun unhealthyPausesWithDoubling() {
        var pacer = TransferPacer()
        assertFalse(pacer.allowSend(0, true))
        assertEquals(1_000L, pacer.pauseUntilMs)
        assertFalse(pacer.allowSend(500, true))
        assertFalse(pacer.allowSend(1_000, true))
        assertEquals(3_000L, pacer.pauseUntilMs)
        assertEquals(4_000, pacer.currentPauseMs)
        assertFalse(pacer.allowSend(3_000, true))
        assertEquals(4_000, pacer.currentPauseMs)
        assertEquals(7_000L, pacer.pauseUntilMs)
    }

    @Test
    fun recoversAfterHealthySeconds() {
        var pacer = TransferPacer()
        pacer.allowSend(0, true)
        assertFalse(pacer.allowSend(500, false))
        assertTrue(pacer.allowSend(1_000, false))
        pacer.allowSend(4_000, false)
        assertEquals(1_000, pacer.currentPauseMs)
    }

    @Test
    fun roundRobinAcrossDevices() {
        val robin = BulkRoundRobin()
        val a = byteArrayOf(1)
        val b = byteArrayOf(2)
        robin.register(a)
        robin.register(b)
        assertTrue(a.contentEquals(robin.next { it.contentEquals(a) || it.contentEquals(b) }))
        assertTrue(b.contentEquals(robin.next { it.contentEquals(a) || it.contentEquals(b) }))
        assertTrue(a.contentEquals(robin.next { it.contentEquals(a) || it.contentEquals(b) }))
    }
}
