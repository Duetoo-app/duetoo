@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Message type IDs for capability `0x0032 SHARED_KM` (Spec 026). */
object SharedKmMessageType {
    const val KM_STATE: Int = 0x01
    const val KM_ENTER: Int = 0x02
    const val KM_LEAVE: Int = 0x03
    const val KM_POINTER: Int = 0x04
    const val KM_KEY: Int = 0x05
    const val KM_NAV: Int = 0x06
}

enum class SharedKmMode(val code: Int) {
    OFF(0),
    READY_STANDARD(1),
    READY_ENHANCED(2),
    NEEDS_PERMISSION(3);

    val isReady: Boolean
        get() = this == READY_STANDARD || this == READY_ENHANCED

    companion object {
        fun fromCode(code: Int): SharedKmMode? = values().firstOrNull { it.code == code }
    }
}

enum class SharedKmStateReason(val code: Int) {
    USER(0),
    FALLBACK(1),
    DISPLAY_ACTIVE(2),
    SCREEN_LOCKED(3);

    companion object {
        fun fromCode(code: Int): SharedKmStateReason? = values().firstOrNull { it.code == code }
    }
}

data class SharedKmState(
    val mode: SharedKmMode,
    val reason: SharedKmStateReason
) {
    fun encode(): ByteArray = byteArrayOf(mode.code.toByte(), reason.code.toByte())

    companion object {
        fun decode(data: ByteArray): SharedKmState? {
            if (data.size < 2) return null
            val mode = SharedKmMode.fromCode(data[0].toInt() and 0xFF) ?: return null
            val reason = SharedKmStateReason.fromCode(data[1].toInt() and 0xFF) ?: return null
            return SharedKmState(mode, reason)
        }
    }
}

enum class SharedKmEdge(val code: Int) {
    LEFT(0),
    RIGHT(1),
    TOP(2),
    BOTTOM(3);

    companion object {
        fun fromCode(code: Int): SharedKmEdge? = values().firstOrNull { it.code == code }
    }
}

enum class SharedKmLeaveReason(val code: Int) {
    EDGE_RETURN(0),
    HOTKEY(1),
    DISCONNECT(2),
    SCREEN_LOCKED(3),
    WATCHDOG(4);

    companion object {
        fun fromCode(code: Int): SharedKmLeaveReason? = values().firstOrNull { it.code == code }
    }
}

data class SharedKmEnter(
    val edge: SharedKmEdge,
    val entryNorm: Int,
    val cursorVisible: Boolean = true
) {
    fun encode(): ByteArray = ByteBuffer.allocate(4)
        .order(ByteOrder.BIG_ENDIAN)
        .put(edge.code.toByte())
        .putShort(entryNorm.toShort())
        .put(if (cursorVisible) 1.toByte() else 0.toByte())
        .array()

    companion object {
        fun decode(data: ByteArray): SharedKmEnter? {
            if (data.size < 4) return null
            val edge = SharedKmEdge.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 3).order(ByteOrder.BIG_ENDIAN)
            val entryNorm = buf.short.toInt() and 0xFFFF
            val visible = buf.get().toInt() != 0
            return SharedKmEnter(edge, entryNorm, visible)
        }
    }
}

data class SharedKmLeave(
    val edge: SharedKmEdge,
    val exitNorm: Int,
    val reason: SharedKmLeaveReason
) {
    fun encode(): ByteArray = ByteBuffer.allocate(4)
        .order(ByteOrder.BIG_ENDIAN)
        .put(edge.code.toByte())
        .putShort(exitNorm.toShort())
        .put(reason.code.toByte())
        .array()

    companion object {
        fun decode(data: ByteArray): SharedKmLeave? {
            if (data.size < 4) return null
            val edge = SharedKmEdge.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 3).order(ByteOrder.BIG_ENDIAN)
            val exitNorm = buf.short.toInt() and 0xFFFF
            val reason = SharedKmLeaveReason.fromCode(buf.get().toInt() and 0xFF) ?: return null
            return SharedKmLeave(edge, exitNorm, reason)
        }
    }
}

enum class SharedKmPointerAction(val code: Int) {
    MOVE(0),
    DOWN(1),
    UP(2),
    CANCEL(3),
    SCROLL(4),
    RIGHT_CLICK(5);

    companion object {
        fun fromCode(code: Int): SharedKmPointerAction? = values().firstOrNull { it.code == code }
    }
}

data class SharedKmPointerEvent(
    val action: SharedKmPointerAction,
    val normX: Int,
    val normY: Int,
    val deltaX: Int,
    val deltaY: Int,
    val timestampMs: Long
) {
    fun encode(): ByteArray = ByteBuffer.allocate(13)
        .order(ByteOrder.BIG_ENDIAN)
        .put(action.code.toByte())
        .putShort(normX.toShort())
        .putShort(normY.toShort())
        .putShort(deltaX.toShort())
        .putShort(deltaY.toShort())
        .putInt(timestampMs.toInt())
        .array()

    companion object {
        fun decode(data: ByteArray): SharedKmPointerEvent? {
            if (data.size < 13) return null
            val action = SharedKmPointerAction.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 12).order(ByteOrder.BIG_ENDIAN)
            return SharedKmPointerEvent(
                action = action,
                normX = buf.short.toInt() and 0xFFFF,
                normY = buf.short.toInt() and 0xFFFF,
                deltaX = buf.short.toInt(),
                deltaY = buf.short.toInt(),
                timestampMs = buf.int.toLong() and 0xFFFF_FFFFL
            )
        }
    }
}
