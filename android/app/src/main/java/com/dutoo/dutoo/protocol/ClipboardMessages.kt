package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets

/** CLIPBOARD capability message types (Spec 022, id `0x0011`). */
object ClipboardMessageType {
    const val STATE = 1
    const val TEXT = 2
    const val RESULT = 3
}

/** Result codes for `CLIP_RESULT` (Spec 022 §2.2). */
object ClipboardResultCode {
    const val APPLIED = 0
    const val NOT_ACCEPTING = 1
    const val DUPLICATE = 2
    const val SUPERSEDED = 3
    const val TOO_LARGE = 4
    const val INVALID = 5
    const val RATE_LIMITED = 6
    const val WRITE_FAILED = 7
    const val UNAVAILABLE = 8
}

/** Consent / availability bits announced in `CLIP_STATE`. */
object ClipboardStateBits {
    const val SENDING = 1
    const val ACCEPTING = 2
    const val MASK = 0x03

    fun packing(sending: Boolean, accepting: Boolean): Int {
        var bits = 0
        if (sending) bits = bits or SENDING
        if (accepting) bits = bits or ACCEPTING
        return bits
    }

    fun sending(bits: Int) = (bits and SENDING) != 0
    fun accepting(bits: Int) = (bits and ACCEPTING) != 0
}

/** Hard limits and CAPS params for CLIPBOARD revision 1. */
object ClipboardLimits {
    const val HARD_MAX_TEXT_BYTES = 32_000
    const val INLINE_TEXT_MAX_BYTES = 4_087
    const val DEFAULT_MAX_TEXT_BYTES = 32_000
    const val PARAMS_TLV_TYPE_MAX_TEXT = 0x01
}

/** Decoded / encoded CLIPBOARD bodies. */
object ClipboardMessages {
    fun encodeState(bits: Int): ByteArray = byteArrayOf((bits and ClipboardStateBits.MASK).toByte())

    fun decodeState(body: ByteArray): Int? =
        if (body.size == 1) body[0].toInt() and ClipboardStateBits.MASK else null

    fun encodeText(clipId: Long, flags: Int, text: ByteArray): ByteArray {
        val buf = ByteBuffer.allocate(8 + 1 + text.size)
        buf.putLong(clipId)
        buf.put((flags and 0x01).toByte())
        buf.put(text)
        return buf.array()
    }

    fun decodeText(body: ByteArray): Triple<Long, Int, ByteArray>? {
        if (body.size < 9) return null
        val buf = ByteBuffer.wrap(body)
        val clipId = buf.long
        val flags = buf.get().toInt() and 0x01
        val text = ByteArray(body.size - 9)
        buf.get(text)
        return Triple(clipId, flags, text)
    }

    fun encodeResult(clipId: Long, result: Int): ByteArray {
        val buf = ByteBuffer.allocate(9)
        buf.putLong(clipId)
        buf.put(result.toByte())
        return buf.array()
    }

    fun decodeResult(body: ByteArray): Pair<Long, Int>? {
        if (body.size != 9) return null
        val buf = ByteBuffer.wrap(body)
        return buf.long to (buf.get().toInt() and 0xff)
    }

    fun requiresStream(textByteCount: Int): Boolean =
        textByteCount > ClipboardLimits.INLINE_TEXT_MAX_BYTES

    fun controlText(clipId: Long, flags: Int, text: ByteArray, streamId: Long): ControlMessage {
        val body = encodeText(clipId, flags, text)
        val flagsBits =
            if (streamId != 0L) ControlFlags.FLOW_CONTROLLED or ControlFlags.END_STREAM else 0
        return ControlMessage(
            flagsBits,
            ControlCapabilityId.CLIPBOARD,
            ClipboardMessageType.TEXT,
            streamId,
            body
        )
    }

    fun controlState(bits: Int): ControlMessage =
        ControlMessage(0, ControlCapabilityId.CLIPBOARD, ClipboardMessageType.STATE, 0, encodeState(bits))

    fun controlResult(clipId: Long, result: Int, streamId: Long): ControlMessage =
        ControlMessage(
            0,
            ControlCapabilityId.CLIPBOARD,
            ClipboardMessageType.RESULT,
            streamId,
            encodeResult(clipId, result)
        )

    /**
     * Encode a Kotlin [String] as UTF-8, replacing unpaired surrogates with U+FFFD
     * before encoding (Spec 022 §2.2).
     */
    fun utf8Bytes(text: String): ByteArray {
        val sanitized = buildString(text.length) {
            var i = 0
            while (i < text.length) {
                val ch = text[i]
                if (ch.isHighSurrogate()) {
                    if (i + 1 < text.length && text[i + 1].isLowSurrogate()) {
                        append(ch)
                        append(text[i + 1])
                        i += 2
                    } else {
                        append('\uFFFD')
                        i += 1
                    }
                } else if (ch.isLowSurrogate()) {
                    append('\uFFFD')
                    i += 1
                } else {
                    append(ch)
                    i += 1
                }
            }
        }
        return sanitized.toByteArray(StandardCharsets.UTF_8)
    }

    fun isValidUtf8(bytes: ByteArray): Boolean {
        val decoder = StandardCharsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        return try {
            decoder.decode(ByteBuffer.wrap(bytes))
            true
        } catch (_: CharacterCodingException) {
            false
        }
    }
}

/** CAPS params TLV for CLIPBOARD (`maxTextBytes`). */
object ClipboardParams {
    fun encode(maxTextBytes: Int = ClipboardLimits.DEFAULT_MAX_TEXT_BYTES): ByteArray {
        val capped = minOf(maxTextBytes, ClipboardLimits.HARD_MAX_TEXT_BYTES)
        val buf = ByteBuffer.allocate(6)
        buf.put(ClipboardLimits.PARAMS_TLV_TYPE_MAX_TEXT.toByte())
        buf.put(4)
        buf.putInt(capped)
        return buf.array()
    }

    fun decodeMaxTextBytes(params: ByteArray): Int {
        var offset = 0
        var found: Int? = null
        while (offset + 2 <= params.size) {
            val type = params[offset].toInt() and 0xff
            val length = params[offset + 1].toInt() and 0xff
            offset += 2
            if (offset + length > params.size) break
            if (type == ClipboardLimits.PARAMS_TLV_TYPE_MAX_TEXT && length == 4) {
                found = ByteBuffer.wrap(params, offset, 4).int
            }
            offset += length
        }
        val value = found ?: ClipboardLimits.DEFAULT_MAX_TEXT_BYTES
        return minOf(value, ClipboardLimits.HARD_MAX_TEXT_BYTES)
    }

    val descriptor: CapabilityDescriptor
        get() = CapabilityDescriptor(
            ControlCapabilityId.CLIPBOARD,
            1,
            CapabilityRoles.ALL,
            encode(),
            ControlPriority.INTERACTIVE
        )
}
