package com.dutoo.dutoo

enum class TouchEventType {
    DOWN,
    MOVE,
    UP,
    SCROLL,
    RIGHT_DOWN,
    RIGHT_UP,
    PINCH
}

data class TouchEvent(
    val type: TouchEventType,
    val x: Float,
    val y: Float,
    val pressure: Float = 1.0f
)

class TouchHandler {

    var currentEvent: TouchEvent? = null
        private set

    private var lastY: Float = 0f

    fun handleDown(x: Float, y: Float, pressure: Float = 1.0f) {
        currentEvent = TouchEvent(TouchEventType.DOWN, x, y, pressure)
        lastY = y
    }

    fun handleMove(x: Float, y: Float, pressure: Float = 1.0f) {
        currentEvent = TouchEvent(TouchEventType.MOVE, x, y, pressure)
    }

    fun handleUp(x: Float, y: Float, pressure: Float = 1.0f) {
        currentEvent = TouchEvent(TouchEventType.UP, x, y, pressure)
    }

    fun handleScroll(y: Float) {
        val delta = y - lastY
        currentEvent = TouchEvent(TouchEventType.SCROLL, 0f, delta, 1.0f)
        lastY = y
    }

    /** Direct scroll delta (Spec 018 gesture policy). */
    fun handleScrollDelta(deltaY: Float, x: Float = 0f, y: Float = 0f) {
        currentEvent = TouchEvent(TouchEventType.SCROLL, x, deltaY, 1.0f)
        lastY = y
    }

    fun handlePinch(x: Float, y: Float, scaleDelta: Float) {
        currentEvent = TouchEvent(TouchEventType.PINCH, x, y, scaleDelta)
    }

    fun eventsFor(output: GestureOutput): List<TouchEvent> {
        return when (output.kind) {
            GestureKind.NONE -> emptyList()
            GestureKind.LEFT_DOWN -> {
                handleDown(output.x, output.y)
                listOfNotNull(currentEvent)
            }
            GestureKind.LEFT_MOVE -> {
                handleMove(output.x, output.y)
                listOfNotNull(currentEvent)
            }
            GestureKind.LEFT_UP, GestureKind.FORCE_UP -> {
                handleUp(output.x, output.y)
                listOfNotNull(currentEvent)
            }
            GestureKind.SCROLL -> {
                handleScrollDelta(output.value, output.x, output.y)
                listOfNotNull(currentEvent)
            }
            GestureKind.RIGHT_CLICK -> {
                val down = TouchEvent(TouchEventType.RIGHT_DOWN, output.x, output.y)
                val up = TouchEvent(TouchEventType.RIGHT_UP, output.x, output.y)
                currentEvent = up
                listOf(down, up)
            }
            GestureKind.PINCH -> {
                handlePinch(output.x, output.y, output.value)
                listOfNotNull(currentEvent)
            }
        }
    }
}
