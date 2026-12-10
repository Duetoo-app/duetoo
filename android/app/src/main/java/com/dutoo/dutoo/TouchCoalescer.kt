package com.dutoo.dutoo

/**
 * Collapses pointer moves that have not been written yet.
 * A late drag jumps to the newest point instead of replaying every step.
 * Scroll deltas are kept, because each one is a change rather than a position.
 */
class TouchCoalescer {
    private val pending = ArrayList<TouchEvent>()

    fun add(event: TouchEvent) {
        val last = pending.lastOrNull()
        if (event.type == TouchEventType.MOVE && last?.type == TouchEventType.MOVE) {
            pending[pending.lastIndex] = event
        } else {
            pending.add(event)
        }
    }

    fun isEmpty(): Boolean = pending.isEmpty()

    fun drain(): List<TouchEvent> {
        if (pending.isEmpty()) return emptyList()
        val events = pending.toList()
        pending.clear()
        return events
    }
}
