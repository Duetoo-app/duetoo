package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-K8 — serial resolve, dedupe, retry on already-active, lost removes. */
class ResolveQueueTest {
    @Test
    fun serializesAndDedupes() {
        val queue = ResolveQueue()
        assertTrue(queue.enqueue(ResolveQueue.Request("a", "k1")))
        assertFalse(queue.enqueue(ResolveQueue.Request("a", "k1")))
        assertTrue(queue.enqueue(ResolveQueue.Request("b", "k2")))
        assertEquals(ResolveQueue.Request("a", "k1"), queue.nextToStart())
        assertTrue(queue.isBusy)
        assertNull(queue.nextToStart())
        queue.onResolved("a")
        assertEquals(ResolveQueue.Request("b", "k2"), queue.nextToStart())
    }

    @Test
    fun alreadyActiveRequeues() {
        val queue = ResolveQueue()
        queue.enqueue(ResolveQueue.Request("a", "k1"))
        queue.nextToStart()
        queue.onFailed("a", alreadyActive = true)
        assertEquals(ResolveQueue.Request("a", "k1"), queue.nextToStart())
    }

    @Test
    fun lostRemovesPendingAndActive() {
        val queue = ResolveQueue()
        queue.enqueue(ResolveQueue.Request("a", "k1"))
        queue.enqueue(ResolveQueue.Request("b", "k2"))
        queue.nextToStart()
        queue.onLost("a")
        assertFalse(queue.isBusy)
        queue.onLost("b")
        assertEquals(0, queue.pendingCount)
    }
}
