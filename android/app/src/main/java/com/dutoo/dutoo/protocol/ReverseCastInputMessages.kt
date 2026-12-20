@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Message type IDs for capability `0x0031 REVERSE_CAST_INPUT` (Spec 025). */
object ReverseCastInputMessageType {
    const val CONTROL_STATE: Int = 0x01
    const val POINTER_EVENT: Int = 0x02
    const val KEY_EVENT: Int = 0x03
    const val NAV_ACTION: Int = 0x04
}

enum class ReverseCastInputMode(val code: Int) {
    OFF(0),
    STANDARD(1),
    ENHANCED(2),
    NEEDS_PERMISSION(3);

    val isInteractive: Boolean
        get() = this == STANDARD || this == ENHANCED

    companion object {
        fun fromCode(code: Int): ReverseCastInputMode? = values().firstOrNull { it.code == code }
    }
}

enum class ReverseCastInputReason(val code: Int) {
    USER(0),
    FALLBACK(1),
    CAST_INACTIVE(2);

    companion object {
        fun fromCode(code: Int): ReverseCastInputReason? = values().firstOrNull { it.code == code }
    }
}

data class CastControlState(
    val mode: ReverseCastInputMode,
    val reason: ReverseCastInputReason
) {
    fun encode(): ByteArray = byteArrayOf(mode.code.toByte(), reason.code.toByte())

    companion object {
        fun decode(data: ByteArray): CastControlState? {
            if (data.size < 2) return null
            val mode = ReverseCastInputMode.fromCode(data[0].toInt() and 0xFF) ?: return null
            val reason = ReverseCastInputReason.fromCode(data[1].toInt() and 0xFF) ?: return null
            return CastControlState(mode, reason)
        }
    }
}

enum class ReverseCastPointerAction(val code: Int) {
    DOWN(0),
    MOVE(1),
    UP(2),
    CANCEL(3),
    SCROLL(4);

    companion object {
        fun fromCode(code: Int): ReverseCastPointerAction? = values().firstOrNull { it.code == code }
    }
}

data class CastPointerEvent(
    val action: ReverseCastPointerAction,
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
        fun decode(data: ByteArray): CastPointerEvent? {
            if (data.size < 13) return null
            val action = ReverseCastPointerAction.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 12).order(ByteOrder.BIG_ENDIAN)
            return CastPointerEvent(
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

enum class ReverseCastKeyAction(val code: Int) {
    DOWN(0),
    UP(1),
    TEXT(2);

    companion object {
        fun fromCode(code: Int): ReverseCastKeyAction? = values().firstOrNull { it.code == code }
    }
}

enum class ReverseCastLogicalKey(val code: Int) {
    NONE(0),
    ENTER(1),
    BACKSPACE(2),
    TAB(3),
    ESCAPE(4),
    ARROW_UP(5),
    ARROW_DOWN(6),
    ARROW_LEFT(7),
    ARROW_RIGHT(8),
    DELETE_FORWARD(9),
    SPACE(10);

    companion object {
        fun fromCode(code: Int): ReverseCastLogicalKey? = values().firstOrNull { it.code == code }
    }
}

data class CastKeyEvent(
    val action: ReverseCastKeyAction,
    val logicalKey: ReverseCastLogicalKey,
    val modifiers: Int,
    val text: String
) {
    fun encode(): ByteArray? {
        val utf8 = text.toByteArray(Charsets.UTF_8)
        if (utf8.size > MAX_TEXT_BYTES) return null
        return ByteBuffer.allocate(6 + utf8.size)
            .order(ByteOrder.BIG_ENDIAN)
            .put(action.code.toByte())
            .putShort(logicalKey.code.toShort())
            .put(modifiers.toByte())
            .putShort(utf8.size.toShort())
            .put(utf8)
            .array()
    }

    companion object {
        private const val MAX_TEXT_BYTES = 1024

        fun decode(data: ByteArray): CastKeyEvent? {
            if (data.size < 6) return null
            val action = ReverseCastKeyAction.fromCode(data[0].toInt() and 0xFF) ?: return null
            val buf = ByteBuffer.wrap(data, 1, 5).order(ByteOrder.BIG_ENDIAN)
            val key = ReverseCastLogicalKey.fromCode(buf.short.toInt() and 0xFFFF) ?: return null
            val modifiers = buf.get().toInt() and 0xFF
            val len = buf.short.toInt() and 0xFFFF
            if (data.size < 6 + len) return null
            val text = String(data, 6, len, Charsets.UTF_8)
            return CastKeyEvent(action, key, modifiers, text)
        }
    }
}

enum class ReverseCastNavActionType(val code: Int) {
    BACK(1),
    HOME(2),
    RECENTS(3),
    NOTIFICATIONS(4);

    companion object {
        fun fromCode(code: Int): ReverseCastNavActionType? = values().firstOrNull { it.code == code }
    }
}

data class CastNavAction(val action: ReverseCastNavActionType) {
    fun encode(): ByteArray = byteArrayOf(action.code.toByte())

    companion object {
        fun decode(data: ByteArray): CastNavAction? {
            if (data.isEmpty()) return null
            val action = ReverseCastNavActionType.fromCode(data[0].toInt() and 0xFF) ?: return null
            return CastNavAction(action)
        }
    }
}
