@file:Suppress("ReturnCount")

package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer

/** Message type ids under capability `0x0034 PEN_STYLUS` (Spec 028). */
object PenStylusMessageType {
    const val PEN_EVENT = 0x0001
    const val PEN_CONFIG = 0x0002
}

/** Stylus action over `0x0034 PEN_STYLUS`. */
enum class PenAction(val wire: Int) {
    HOVER_ENTER(0),
    HOVER_MOVE(1),
    HOVER_EXIT(2),
    DOWN(3),
    MOVE(4),
    UP(5),
    CANCEL(6);

    val isContact: Boolean
        get() = this == DOWN || this == MOVE

    val isHover: Boolean
        get() = this == HOVER_ENTER || this == HOVER_MOVE

    companion object {
        fun fromWire(value: Int): PenAction? = entries.firstOrNull { it.wire == value }
    }
}

/** Active stylus tool tip. */
enum class PenToolType(val wire: Int) {
    PEN(0),
    ERASER(1);

    companion object {
        fun fromWire(value: Int): PenToolType? = entries.firstOrNull { it.wire == value }
    }
}

/** Barrel button bitmask for [PenEvent.buttons]. */
object PenButtonMask {
    const val PRIMARY_BARREL = 0x01
    const val SECONDARY_BARREL = 0x02
}

/** Feature flags advertised in `0x0034` TLV `0x01`. */
object PenFeatureMask {
    const val PRESSURE = 0x01
    const val TILT = 0x02
    const val HOVER = 0x04
    const val ERASER = 0x08
    const val ALL = PRESSURE or TILT or HOVER or ERASER
}

/** One stylus sample sent from Android to Host (`0x0001 PEN_EVENT`, 15 bytes big-endian). */
data class PenEvent(
    val action: PenAction,
    val toolType: PenToolType,
    val buttons: Int = 0,
    val normX: Int,
    val normY: Int,
    val pressure: Int,
    val tiltX: Int,
    val tiltY: Int,
    val timestampMs: Long
) {
    fun encode(): ByteArray = ByteBuffer.allocate(WIRE_SIZE)
        .put(action.wire.toByte())
        .put(toolType.wire.toByte())
        .put((buttons and 0xFF).toByte())
        .putShort((normX.coerceIn(0, MAX_U16)).toShort())
        .putShort((normY.coerceIn(0, MAX_U16)).toShort())
        .putShort((pressure.coerceIn(0, MAX_U16)).toShort())
        .put(tiltX.coerceIn(-MAX_TILT_DEG, MAX_TILT_DEG).toByte())
        .put(tiltY.coerceIn(-MAX_TILT_DEG, MAX_TILT_DEG).toByte())
        .putInt((timestampMs and 0xFFFF_FFFFL).toInt())
        .array()

    companion object {
        const val WIRE_SIZE = 15
        const val MAX_U16 = 0xFFFF
        const val MAX_TILT_DEG = 90

        fun decode(bytes: ByteArray): PenEvent? {
            if (bytes.size != WIRE_SIZE) return null
            val action = PenAction.fromWire(bytes[0].toInt() and 0xFF) ?: return null
            val toolType = PenToolType.fromWire(bytes[1].toInt() and 0xFF) ?: return null
            val tiltX = bytes[9].toInt()
            val tiltY = bytes[10].toInt()
            if (tiltX !in -MAX_TILT_DEG..MAX_TILT_DEG || tiltY !in -MAX_TILT_DEG..MAX_TILT_DEG) {
                return null
            }
            return PenEvent(
                action = action,
                toolType = toolType,
                buttons = bytes[2].toInt() and 0xFF,
                normX = readU16(bytes, 3),
                normY = readU16(bytes, 5),
                pressure = readU16(bytes, 7),
                tiltX = tiltX,
                tiltY = tiltY,
                timestampMs = readU32(bytes, 11)
            )
        }
    }
}

/** Host → Android configuration message (`0x0002 PEN_CONFIG`, 2 bytes). */
data class PenConfig(
    val enabled: Boolean,
    val palmRejection: Boolean
) {
    fun encode(): ByteArray = byteArrayOf(
        if (enabled) 1 else 0,
        if (palmRejection) 1 else 0
    )

    companion object {
        const val WIRE_SIZE = 2

        fun decode(bytes: ByteArray): PenConfig? {
            if (bytes.size != WIRE_SIZE) return null
            val enabledByte = bytes[0].toInt() and 0xFF
            val palmByte = bytes[1].toInt() and 0xFF
            if (enabledByte > 1 || palmByte > 1) return null
            return PenConfig(
                enabled = enabledByte == 1,
                palmRejection = palmByte == 1
            )
        }
    }
}
