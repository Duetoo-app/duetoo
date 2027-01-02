package com.dutoo.dutoo.protocol

/**
 * Spec 061 — Platform-agnostic 16-byte binary UDP Separate Cursor Plane protocol (`duetoo-cursor/v1`).
 * Matches `CursorPlaneProtocol.swift` byte-for-byte.
 */
object CursorPlaneProtocol {
    const val PACKET_SIZE = 16
    const val VERSION: Byte = 1
    const val DEFAULT_UDP_PORT = 45890

    private val MAGIC = byteArrayOf(0x44, 0x54, 0x43, 0x52) // "DTCR"

    enum class Shape(val code: Int) {
        ARROW(0),
        I_BEAM(1),
        POINTING_HAND(2);

        companion object {
            fun fromCode(code: Int): Shape = values().firstOrNull { it.code == code } ?: ARROW
        }
    }

    data class Packet(
        val visible: Boolean,
        val shape: Shape,
        val normX: Float,
        val normY: Float,
        val seq: Long,
        val sessionTag: Int = 0
    )

    fun encode(packet: Packet): ByteArray {
        val out = ByteArray(PACKET_SIZE)
        System.arraycopy(MAGIC, 0, out, 0, 4)
        out[4] = VERSION
        val visBit = if (packet.visible) 0x01 else 0x00
        val shapeBits = (packet.shape.code and 0x07) shl 1
        out[5] = (visBit or shapeBits).toByte()

        val qx = (packet.normX.coerceIn(0f, 1f) * 65535f).toInt()
        val qy = (packet.normY.coerceIn(0f, 1f) * 65535f).toInt()
        out[6] = ((qx ushr 8) and 0xFF).toByte()
        out[7] = (qx and 0xFF).toByte()
        out[8] = ((qy ushr 8) and 0xFF).toByte()
        out[9] = (qy and 0xFF).toByte()

        val seq32 = packet.seq.toInt()
        out[10] = ((seq32 ushr 24) and 0xFF).toByte()
        out[11] = ((seq32 ushr 16) and 0xFF).toByte()
        out[12] = ((seq32 ushr 8) and 0xFF).toByte()
        out[13] = (seq32 and 0xFF).toByte()
        val tag16 = packet.sessionTag and 0xFFFF
        out[14] = ((tag16 ushr 8) and 0xFF).toByte()
        out[15] = (tag16 and 0xFF).toByte()
        return out
    }

    private fun hasValidHeader(bytes: ByteArray): Boolean =
        bytes[0] == MAGIC[0] &&
            bytes[1] == MAGIC[1] &&
            bytes[2] == MAGIC[2] &&
            bytes[3] == MAGIC[3] &&
            bytes[4] == VERSION

    fun decode(bytes: ByteArray, length: Int = bytes.size): Packet? {
        if (length < PACKET_SIZE || !hasValidHeader(bytes)) return null
        val flags = bytes[5].toInt() and 0xFF
        val visible = (flags and 0x01) != 0
        val shape = Shape.fromCode((flags ushr 1) and 0x07)
        val qx = ((bytes[6].toInt() and 0xFF) shl 8) or (bytes[7].toInt() and 0xFF)
        val qy = ((bytes[8].toInt() and 0xFF) shl 8) or (bytes[9].toInt() and 0xFF)
        val seq = (
            ((bytes[10].toInt() and 0xFF).toLong() shl 24) or
                ((bytes[11].toInt() and 0xFF).toLong() shl 16) or
                ((bytes[12].toInt() and 0xFF).toLong() shl 8) or
                (bytes[13].toInt() and 0xFF).toLong()
            )
        val sessionTag = ((bytes[14].toInt() and 0xFF) shl 8) or (bytes[15].toInt() and 0xFF)
        return Packet(
            visible = visible,
            shape = shape,
            normX = qx / 65535f,
            normY = qy / 65535f,
            seq = seq,
            sessionTag = sessionTag
        )
    }

    fun isNewer(incoming: Long, lastAccepted: Long): Boolean {
        val delta = (incoming.toInt() - lastAccepted.toInt())
        return delta > 0
    }
}
