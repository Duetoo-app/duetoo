package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PointerAndCableTest {
    @Test
    fun waitingMovesCollapseToTheLatest() {
        val queue = TouchCoalescer()
        queue.add(TouchEvent(TouchEventType.DOWN, 0.1f, 0.1f))
        queue.add(TouchEvent(TouchEventType.MOVE, 0.2f, 0.2f))
        queue.add(TouchEvent(TouchEventType.MOVE, 0.5f, 0.4f))
        queue.add(TouchEvent(TouchEventType.MOVE, 0.9f, 0.8f))
        queue.add(TouchEvent(TouchEventType.UP, 0.9f, 0.8f))
        val drained = queue.drain()
        assertEquals(3, drained.size)
        assertEquals(TouchEventType.DOWN, drained[0].type)
        assertEquals(TouchEventType.MOVE, drained[1].type)
        assertEquals(0.9f, drained[1].x)
        assertEquals(TouchEventType.UP, drained[2].type)
        assertTrue(queue.drain().isEmpty())
    }

    @Test
    fun scrollsAreNotCollapsed() {
        val queue = TouchCoalescer()
        queue.add(TouchEvent(TouchEventType.SCROLL, 0f, 0.1f))
        queue.add(TouchEvent(TouchEventType.SCROLL, 0f, 0.2f))
        assertEquals(2, queue.drain().size)
    }

    @Test
    fun cableButtonAppearsOnlyForAComputer() {
        assertFalse(CableLink.visible(false, false, false))
        assertFalse(CableLink.visible(true, false, false))
        assertTrue(CableLink.visible(true, true, true))
        assertTrue(CableLink.visible(true, true, false))
    }

    @Test
    fun cableFailureNamesDebuggingAndTheTunnel() {
        assertEquals(CableProblem.DEBUGGING_OFF, CableLink.problem(adb = false, portOpen = false))
        assertEquals(CableProblem.TUNNEL_CLOSED, CableLink.problem(adb = true, portOpen = false))
        assertNull(CableLink.problem(adb = true, portOpen = true))
    }
}
