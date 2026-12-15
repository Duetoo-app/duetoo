package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TouchHandlerTest {
    @Test
    fun downMoveUpAndScrollUpdateCurrentEvent() {
        val handler = TouchHandler()
        handler.handleDown(0.1f, 0.2f)
        assertEquals(TouchEventType.DOWN, handler.currentEvent!!.type)
        assertEquals(0.1f, handler.currentEvent!!.x)
        assertEquals(0.2f, handler.currentEvent!!.y)

        handler.handleMove(0.3f, 0.4f)
        assertEquals(TouchEventType.MOVE, handler.currentEvent!!.type)

        handler.handleUp(0.5f, 0.6f)
        assertEquals(TouchEventType.UP, handler.currentEvent!!.type)

        handler.handleDown(0f, 0.25f)
        handler.handleScroll(0.55f)
        assertNotNull(handler.currentEvent)
        assertEquals(TouchEventType.SCROLL, handler.currentEvent!!.type)
        assertEquals(0.30f, handler.currentEvent!!.y, 0.0001f)
    }

    @Test
    fun scrollDeltaCanBeNegative() {
        val handler = TouchHandler()
        handler.handleScrollDelta(-0.05f, 0.2f, 0.3f)
        assertEquals(TouchEventType.SCROLL, handler.currentEvent!!.type)
        assertEquals(-0.05f, handler.currentEvent!!.y, 0.0001f)
    }

    @Test
    fun rightClickEmitsDownAndUp() {
        val handler = TouchHandler()
        val events = handler.eventsFor(
            GestureOutput(GestureKind.RIGHT_CLICK, 0.4f, 0.6f)
        )
        assertEquals(
            listOf(TouchEventType.RIGHT_DOWN, TouchEventType.RIGHT_UP),
            events.map { it.type }
        )
    }

    @Test
    fun pinchUsesPressureForScaleDelta() {
        val handler = TouchHandler()
        val events = handler.eventsFor(
            GestureOutput(GestureKind.PINCH, 0.5f, 0.5f, -0.08f)
        )
        assertEquals(TouchEventType.PINCH, events.single().type)
        assertEquals(-0.08f, events.single().pressure, 0.0001f)
    }

    @Test
    fun eventsForCoversLeftAndScrollKinds() {
        val handler = TouchHandler()
        assertEquals(
            TouchEventType.DOWN,
            handler.eventsFor(GestureOutput(GestureKind.LEFT_DOWN, 0.1f, 0.2f)).single().type
        )
        assertEquals(
            TouchEventType.MOVE,
            handler.eventsFor(GestureOutput(GestureKind.LEFT_MOVE, 0.2f, 0.3f)).single().type
        )
        assertEquals(
            TouchEventType.UP,
            handler.eventsFor(GestureOutput(GestureKind.FORCE_UP, 0.2f, 0.3f)).single().type
        )
        assertEquals(
            TouchEventType.SCROLL,
            handler.eventsFor(
                GestureOutput(GestureKind.SCROLL, 0.2f, 0.3f, -0.1f)
            ).single().type
        )
        assertTrue(handler.eventsFor(GestureOutput(GestureKind.NONE)).isEmpty())
    }
}
