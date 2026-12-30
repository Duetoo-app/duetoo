package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TouchGesturePolicyTest {
    private val policy = TouchGesturePolicy(
        longPressMs = 450L,
        tapSlop = 0.02f,
        twoFingerTapMaxMs = 350L,
        pinchThreshold = 0.04f
    )

    @Test
    fun singleFingerDownMoveUp() {
        val down = policy.onSample(
            GestureSample(1, GestureAction.DOWN, 0.2f, 0.3f, eventTimeMs = 0)
        )
        assertEquals(listOf(GestureKind.LEFT_DOWN), down.map { it.kind })

        val move = policy.onSample(
            GestureSample(1, GestureAction.MOVE, 0.25f, 0.35f, eventTimeMs = 40)
        )
        assertEquals(listOf(GestureKind.LEFT_MOVE), move.map { it.kind })

        val up = policy.onSample(
            GestureSample(1, GestureAction.UP, 0.25f, 0.35f, eventTimeMs = 80)
        )
        assertEquals(listOf(GestureKind.LEFT_UP), up.map { it.kind })
    }

    @Test
    fun longPressBecomesRightClick() {
        policy.onSample(GestureSample(1, GestureAction.DOWN, 0.4f, 0.5f, eventTimeMs = 0))
        val held = policy.onSample(
            GestureSample(1, GestureAction.MOVE, 0.401f, 0.5f, eventTimeMs = 500)
        )
        assertEquals(
            listOf(GestureKind.FORCE_UP, GestureKind.RIGHT_CLICK),
            held.map { it.kind }
        )
    }

    @Test
    fun twoFingerTapIsRightClick() {
        policy.onSample(GestureSample(1, GestureAction.DOWN, 0.3f, 0.3f, eventTimeMs = 0))
        policy.onSample(
            GestureSample(
                2,
                GestureAction.POINTER_DOWN,
                0.3f,
                0.3f,
                0.35f,
                0.32f,
                eventTimeMs = 20
            )
        )
        val up = policy.onSample(
            GestureSample(
                1,
                GestureAction.POINTER_UP,
                0.3f,
                0.3f,
                0.35f,
                0.32f,
                eventTimeMs = 100
            )
        )
        assertEquals(listOf(GestureKind.RIGHT_CLICK), up.map { it.kind })
    }

    @Test
    fun twoFingerVerticalMoveScrollsBothWays() {
        policy.onSample(
            GestureSample(
                2,
                GestureAction.POINTER_DOWN,
                0.4f,
                0.4f,
                0.5f,
                0.4f,
                eventTimeMs = 0
            )
        )
        val downScroll = policy.onSample(
            GestureSample(
                2,
                GestureAction.MOVE,
                0.4f,
                0.45f,
                0.5f,
                0.45f,
                eventTimeMs = 30
            )
        )
        assertEquals(GestureKind.SCROLL, downScroll.single().kind)
        assertTrue(downScroll.single().value > 0f)

        val upScroll = policy.onSample(
            GestureSample(
                2,
                GestureAction.MOVE,
                0.4f,
                0.40f,
                0.5f,
                0.40f,
                eventTimeMs = 60
            )
        )
        assertEquals(GestureKind.SCROLL, upScroll.single().kind)
        assertTrue(upScroll.single().value < 0f)
    }

    @Test
    fun pinchWhenDistanceChanges() {
        policy.onSample(
            GestureSample(
                2,
                GestureAction.POINTER_DOWN,
                0.4f,
                0.5f,
                0.5f,
                0.5f,
                eventTimeMs = 0
            )
        )
        val pinch = policy.onSample(
            GestureSample(
                2,
                GestureAction.MOVE,
                0.35f,
                0.5f,
                0.55f,
                0.5f,
                eventTimeMs = 40
            )
        )
        assertEquals(GestureKind.PINCH, pinch.single().kind)
        assertTrue(pinch.single().value > 0f)
    }

    @Test
    fun cancelForcesUp() {
        policy.onSample(GestureSample(1, GestureAction.DOWN, 0.1f, 0.2f, eventTimeMs = 0))
        val cancel = policy.onSample(
            GestureSample(1, GestureAction.CANCEL, 0.1f, 0.2f, eventTimeMs = 10)
        )
        assertEquals(listOf(GestureKind.FORCE_UP), cancel.map { it.kind })
    }

    @Test
    fun multiMoveWithoutPriorPointerDownStillWorks() {
        val first = policy.onSample(
            GestureSample(
                2,
                GestureAction.MOVE,
                0.4f,
                0.4f,
                0.5f,
                0.4f,
                eventTimeMs = 0
            )
        )
        assertTrue(first.isEmpty())
        val scrolled = policy.onSample(
            GestureSample(
                2,
                GestureAction.MOVE,
                0.4f,
                0.5f,
                0.5f,
                0.5f,
                eventTimeMs = 20
            )
        )
        assertEquals(GestureKind.SCROLL, scrolled.single().kind)
    }

    @Test
    fun twoFingerDragDoesNotEmitRightClickOnUp() {
        policy.onSample(
            GestureSample(
                2,
                GestureAction.POINTER_DOWN,
                0.4f,
                0.4f,
                0.5f,
                0.4f,
                eventTimeMs = 0
            )
        )
        policy.onSample(
            GestureSample(
                2,
                GestureAction.MOVE,
                0.4f,
                0.55f,
                0.5f,
                0.55f,
                eventTimeMs = 40
            )
        )
        val up = policy.onSample(
            GestureSample(
                1,
                GestureAction.UP,
                0.4f,
                0.55f,
                eventTimeMs = 80
            )
        )
        assertTrue(up.none { it.kind == GestureKind.RIGHT_CLICK })
    }

    @Test
    fun pointerUpWithTwoFingersStillActiveIsIgnored() {
        policy.onSample(
            GestureSample(
                2,
                GestureAction.POINTER_DOWN,
                0.2f,
                0.2f,
                0.3f,
                0.2f,
                eventTimeMs = 0
            )
        )
        val ignored = policy.onSample(
            GestureSample(
                2,
                GestureAction.POINTER_UP,
                0.2f,
                0.2f,
                0.3f,
                0.2f,
                eventTimeMs = 10
            )
        )
        assertTrue(ignored.isEmpty())
    }

    @Test
    fun resetClearsFingerState() {
        policy.onSample(GestureSample(1, GestureAction.DOWN, 0.1f, 0.1f, eventTimeMs = 0))
        policy.reset()
        val move = policy.onSample(
            GestureSample(1, GestureAction.MOVE, 0.2f, 0.2f, eventTimeMs = 10)
        )
        assertTrue(move.isEmpty())
    }

    @Test
    fun longPressAlreadyFiredSkipsFurtherMovesAndUp() {
        policy.onSample(GestureSample(1, GestureAction.DOWN, 0.5f, 0.5f, eventTimeMs = 0))
        policy.onSample(GestureSample(1, GestureAction.MOVE, 0.5f, 0.5f, eventTimeMs = 500))
        val later = policy.onSample(
            GestureSample(1, GestureAction.MOVE, 0.51f, 0.5f, eventTimeMs = 520)
        )
        assertTrue(later.isEmpty())
        val up = policy.onSample(
            GestureSample(1, GestureAction.UP, 0.51f, 0.5f, eventTimeMs = 540)
        )
        assertTrue(up.isEmpty())
    }
}
