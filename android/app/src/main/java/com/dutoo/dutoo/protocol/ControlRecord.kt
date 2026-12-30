package com.dutoo.dutoo.protocol

import java.nio.ByteBuffer

/** Outer framing of the encrypted control record: `CTRL ‖ u32 length ‖ blob`. */
object ControlRecord {
    const val MAGIC = 0x4354524C
    const val MAX_PLAINTEXT = 65_536
    const val MIN_BLOB = TransportCrypto.OVERHEAD + ControlMessage.HEADER_SIZE
    const val MAX_BLOB = TransportCrypto.OVERHEAD + MAX_PLAINTEXT
    private const val PREFIX = 8

    sealed class Decode {
        object NeedMore : Decode()
        object Reject : Decode()
        class Record(
            val nonce: ByteArray,
            val ciphertextAndTag: ByteArray,
            val consumed: Int
        ) : Decode()
    }

    fun encode(nonce: ByteArray, ciphertextAndTag: ByteArray): ByteArray {
        require(nonce.size == TransportCrypto.NONCE_SIZE)
        return ByteBuffer.allocate(PREFIX + nonce.size + ciphertextAndTag.size)
            .putInt(MAGIC)
            .putInt(nonce.size + ciphertextAndTag.size)
            .put(nonce)
            .put(ciphertextAndTag)
            .array()
    }

    /** Rejects an out-of-range length before the body is buffered. */
    fun decode(data: ByteArray): Decode = when {
        data.size < 4 -> Decode.NeedMore
        readU32(data, 0) != MAGIC.toLong() -> Decode.Reject
        data.size < PREFIX -> Decode.NeedMore
        else -> decodeBody(data)
    }

    private fun decodeBody(data: ByteArray): Decode {
        val size = readU32(data, 4)
        if (size !in MIN_BLOB..MAX_BLOB) return Decode.Reject
        val end = PREFIX + size.toInt()
        if (data.size < end) return Decode.NeedMore
        val nonceEnd = PREFIX + TransportCrypto.NONCE_SIZE
        return Decode.Record(
            data.copyOfRange(PREFIX, nonceEnd),
            data.copyOfRange(nonceEnd, end),
            end
        )
    }
}
