package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer

/** Message header flags (Spec 029 section 2.2). Reserved bits are ignored. */
object ControlFlags {
    const val END_STREAM = 1
    const val FLOW_CONTROLLED = 2
    const val MUST_UNDERSTAND = 4
    const val REALTIME = 8
    const val KNOWN_MASK = 0x0F
}

/** Core message types (capability 1). */
object CoreMessageType {
    const val CAPS = 1
    const val PING = 2
    const val PONG = 3
    const val ERROR = 4
    const val CREDIT = 5
    const val STREAM_RESET = 6
    const val STREAM_CLOSE = 7
}

/** Stream id parity: the host opens even ids, the device odd ids. */
object ControlStreamId {
    fun isHostInitiated(id: Long): Boolean = id != 0L && id % 2 == 0L

    fun isDeviceInitiated(id: Long): Boolean = id % 2 == 1L
}

/** Outcome of parsing one decrypted CTRL plaintext. */
sealed class ControlMessageDecode {
    data class Message(val message: ControlMessage) : ControlMessageDecode()
    data class UnsupportedRevision(val version: Int) : ControlMessageDecode()
    object Malformed : ControlMessageDecode()
}

/** One message inside a CTRL record (Spec 029 section 2.2). */
class ControlMessage(
    flags: Int,
    val capabilityId: Int,
    val messageType: Int,
    val streamId: Long,
    val body: ByteArray = ByteArray(0)
) {
    val flags: Int = flags and ControlFlags.KNOWN_MASK

    fun encode(): ByteArray = ByteBuffer.allocate(HEADER_SIZE + body.size)
        .put(HEADER_VERSION.toByte())
        .put(flags.toByte())
        .putShort(capabilityId.toShort())
        .putShort(messageType.toShort())
        .putInt(streamId.toInt())
        .put(body)
        .array()

    override fun equals(other: Any?): Boolean =
        other is ControlMessage &&
            flags == other.flags &&
            capabilityId == other.capabilityId &&
            messageType == other.messageType &&
            streamId == other.streamId &&
            body.contentEquals(other.body)

    override fun hashCode(): Int {
        var result = flags
        result = 31 * result + capabilityId
        result = 31 * result + messageType
        result = 31 * result + streamId.hashCode()
        return 31 * result + body.contentHashCode()
    }

    companion object {
        const val HEADER_VERSION = 1
        const val HEADER_SIZE = 10
        const val MAX_BODY = ControlRecord.MAX_PLAINTEXT - HEADER_SIZE

        fun decode(plaintext: ByteArray): ControlMessageDecode {
            if (plaintext.size !in HEADER_SIZE..ControlRecord.MAX_PLAINTEXT) {
                return ControlMessageDecode.Malformed
            }
            val version = plaintext[0].toInt() and 0xFF
            if (version != HEADER_VERSION) return ControlMessageDecode.UnsupportedRevision(version)
            return ControlMessageDecode.Message(
                ControlMessage(
                    plaintext[1].toInt() and 0xFF,
                    readU16(plaintext, 2),
                    readU16(plaintext, 4),
                    readU32(plaintext, 6),
                    plaintext.copyOfRange(HEADER_SIZE, plaintext.size)
                )
            )
        }

        fun ping(token: Long) = core(CoreMessageType.PING, 0, u32(token))

        fun pong(token: Long) = core(CoreMessageType.PONG, 0, u32(token))

        fun credit(streamId: Long, bytes: Long) = core(CoreMessageType.CREDIT, streamId, u32(bytes))

        fun streamReset(streamId: Long, code: Int) = core(
            CoreMessageType.STREAM_RESET,
            streamId,
            ByteBuffer.allocate(2).putShort(code.toShort()).array()
        )

        fun streamClose(streamId: Long) = core(CoreMessageType.STREAM_CLOSE, streamId)

        fun error(
            code: Int,
            refCapability: Int,
            refType: Int,
            streamId: Long,
            detail: String
        ) = core(
            CoreMessageType.ERROR,
            streamId,
            ControlErrorBody(code, refCapability, refType, detail).encode()
        )

        private fun core(
            type: Int,
            streamId: Long,
            body: ByteArray = ByteArray(0)
        ) = ControlMessage(
            ControlFlags.MUST_UNDERSTAND,
            ControlCapabilityId.CORE,
            type,
            streamId,
            body
        )

        private fun u32(value: Long): ByteArray =
            ByteBuffer.allocate(4).putInt(value.toInt()).array()
    }
}

/** Body of a core `ERROR`. */
data class ControlErrorBody(
    val code: Int,
    val refCapability: Int,
    val refType: Int,
    val detail: String
) {
    fun encode(): ByteArray {
        val text = truncated(detail)
        return ByteBuffer.allocate(FIXED + text.size)
            .putShort(code.toShort())
            .putShort(refCapability.toShort())
            .putShort(refType.toShort())
            .put(text.size.toByte())
            .put(text)
            .array()
    }

    companion object {
        const val MAX_DETAIL = 64
        private const val FIXED = 7

        fun decode(body: ByteArray): ControlErrorBody? {
            if (body.size < FIXED) return null
            val length = body[6].toInt() and 0xFF
            if (length > MAX_DETAIL || body.size != FIXED + length) return null
            val text = try {
                Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(body, FIXED, length)).toString()
            } catch (_: java.nio.charset.CharacterCodingException) {
                return null
            }
            return ControlErrorBody(readU16(body, 0), readU16(body, 2), readU16(body, 4), text)
        }

        private fun truncated(text: String): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            var index = 0
            while (index < text.length) {
                val codePoint = text.codePointAt(index)
                val encoded = String(Character.toChars(codePoint)).toByteArray(Charsets.UTF_8)
                if (out.size() + encoded.size > MAX_DETAIL) break
                out.write(encoded)
                index += Character.charCount(codePoint)
            }
            return out.toByteArray()
        }
    }
}

/** Readers for the fixed bodies of core messages. */
object ControlCoreBody {
    fun token(body: ByteArray): Long? = if (body.size == 4) readU32(body, 0) else null

    /** Credit in 1 ... 2^31 - 1. */
    fun credit(body: ByteArray): Long? = token(body)?.takeIf { it in 1..0x7FFF_FFFFL }

    fun code(body: ByteArray): Int? = if (body.size == 2) readU16(body, 0) else null
}
