package com.opensource.tabletdisplay

enum class TouchEventType {
    DOWN,
    MOVE,
    UP,
    SCROLL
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
}
