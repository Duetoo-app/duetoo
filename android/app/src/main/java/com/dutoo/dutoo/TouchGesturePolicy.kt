package com.dutoo.dutoo

import kotlin.math.hypot

/**
 * Recognizes long-press / two-finger tap / scroll / pinch from pointer samples
 * (Spec 018). Pure policy — no Android framework types.
 */
enum class GestureKind {
    NONE,
    LEFT_DOWN,
    LEFT_MOVE,
    LEFT_UP,
    SCROLL,
    RIGHT_CLICK,
    PINCH,
    FORCE_UP
}

data class GestureSample(
    val pointerCount: Int,
    val action: GestureAction,
    val x0: Float,
    val y0: Float,
    val x1: Float = x0,
    val y1: Float = y0,
    val eventTimeMs: Long
)

enum class GestureAction {
    DOWN,
    MOVE,
    UP,
    POINTER_DOWN,
    POINTER_UP,
    CANCEL
}

data class GestureOutput(
    val kind: GestureKind,
    val x: Float = 0f,
    val y: Float = 0f,
    /** SCROLL: deltaY. PINCH: scale delta. */
    val value: Float = 0f
)

class TouchGesturePolicy(
    private val longPressMs: Long = 450L,
    private val tapSlop: Float = 0.02f,
    private val twoFingerTapMaxMs: Long = 350L,
    private val pinchThreshold: Float = 0.04f
) {
    private var fingerDown = false
    private var downX = 0f
    private var downY = 0f
    private var downAt = 0L
    private var longPressFired = false
    private var lastAvgY = 0f
    private var lastDistance = 0f
    private var multiActive = false
    private var multiDownAt = 0L
    private var multiMoved = false
    private var multiStartX = 0f
    private var multiStartY = 0f

    fun reset() {
        fingerDown = false
        longPressFired = false
        multiActive = false
        multiMoved = false
        lastDistance = 0f
    }

    fun onSample(sample: GestureSample): List<GestureOutput> {
        return when (sample.action) {
            GestureAction.DOWN -> onDown(sample)
            GestureAction.MOVE -> onMove(sample)
            GestureAction.UP -> onUp(sample)
            GestureAction.POINTER_DOWN -> onPointerDown(sample)
            GestureAction.POINTER_UP -> onPointerUp(sample)
            GestureAction.CANCEL -> onCancel()
        }
    }

    private fun onDown(sample: GestureSample): List<GestureOutput> {
        fingerDown = true
        downX = sample.x0
        downY = sample.y0
        downAt = sample.eventTimeMs
        longPressFired = false
        multiActive = false
        return listOf(GestureOutput(GestureKind.LEFT_DOWN, sample.x0, sample.y0))
    }

    private fun onMove(sample: GestureSample): List<GestureOutput> {
        if (sample.pointerCount >= 2) {
            return onMultiMove(sample)
        }
        if (!fingerDown || longPressFired) {
            return emptyList()
        }
        val dist = hypot(sample.x0 - downX, sample.y0 - downY)
        val longPressReady =
            sample.eventTimeMs - downAt >= longPressMs && dist <= tapSlop
        if (longPressReady) {
            longPressFired = true
            return listOf(
                GestureOutput(GestureKind.FORCE_UP, downX, downY),
                GestureOutput(GestureKind.RIGHT_CLICK, downX, downY)
            )
        }
        return listOf(GestureOutput(GestureKind.LEFT_MOVE, sample.x0, sample.y0))
    }

    private fun onUp(sample: GestureSample): List<GestureOutput> {
        if (multiActive) {
            return finishMulti(sample)
        }
        if (!fingerDown) return emptyList()
        fingerDown = false
        if (longPressFired) {
            longPressFired = false
            return emptyList()
        }
        return listOf(GestureOutput(GestureKind.LEFT_UP, sample.x0, sample.y0))
    }

    private fun onPointerDown(sample: GestureSample): List<GestureOutput> {
        val out = mutableListOf<GestureOutput>()
        if (fingerDown && !longPressFired) {
            out.add(GestureOutput(GestureKind.FORCE_UP, downX, downY))
        }
        fingerDown = false
        longPressFired = false
        multiActive = true
        multiMoved = false
        multiDownAt = sample.eventTimeMs
        multiStartX = (sample.x0 + sample.x1) / 2f
        multiStartY = (sample.y0 + sample.y1) / 2f
        lastAvgY = multiStartY
        lastDistance = distance(sample)
        return out
    }

    private fun onMultiMove(sample: GestureSample): List<GestureOutput> {
        if (!multiActive) {
            multiActive = true
            multiDownAt = sample.eventTimeMs
            multiStartX = (sample.x0 + sample.x1) / 2f
            multiStartY = (sample.y0 + sample.y1) / 2f
            lastAvgY = multiStartY
            lastDistance = distance(sample)
            return emptyList()
        }
        val avgX = (sample.x0 + sample.x1) / 2f
        val avgY = (sample.y0 + sample.y1) / 2f
        val dist = distance(sample)
        val pinchDelta = dist - lastDistance
        val scrollDelta = avgY - lastAvgY
        lastAvgY = avgY
        lastDistance = dist
        val moved =
            hypot(avgX - multiStartX, avgY - multiStartY) > tapSlop ||
                kotlin.math.abs(pinchDelta) > pinchThreshold / 2f
        if (moved) multiMoved = true

        if (kotlin.math.abs(pinchDelta) >= pinchThreshold) {
            return listOf(
                GestureOutput(GestureKind.PINCH, avgX, avgY, pinchDelta)
            )
        }
        if (kotlin.math.abs(scrollDelta) > 0.0001f) {
            return listOf(
                GestureOutput(GestureKind.SCROLL, avgX, avgY, scrollDelta)
            )
        }
        return emptyList()
    }

    private fun onPointerUp(sample: GestureSample): List<GestureOutput> {
        if (sample.pointerCount <= 1) {
            return finishMulti(sample)
        }
        return emptyList()
    }

    private fun finishMulti(sample: GestureSample): List<GestureOutput> {
        val wasActive = multiActive
        multiActive = false
        if (!wasActive) return emptyList()
        val duration = sample.eventTimeMs - multiDownAt
        if (!multiMoved && duration <= twoFingerTapMaxMs) {
            return listOf(
                GestureOutput(
                    GestureKind.RIGHT_CLICK,
                    multiStartX,
                    multiStartY
                )
            )
        }
        return emptyList()
    }

    private fun onCancel(): List<GestureOutput> {
        val out = mutableListOf<GestureOutput>()
        if (fingerDown && !longPressFired) {
            out.add(GestureOutput(GestureKind.FORCE_UP, downX, downY))
        }
        reset()
        return out
    }

    private fun distance(sample: GestureSample): Float {
        return hypot(sample.x1 - sample.x0, sample.y1 - sample.y0)
    }
}
