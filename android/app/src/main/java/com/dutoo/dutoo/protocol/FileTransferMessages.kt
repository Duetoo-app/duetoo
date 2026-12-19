@file:Suppress("LoopWithTooManyJumpStatements", "ComplexCondition", "ReturnCount")

package com.dutoo.dutoo.protocol

import java.io.ByteArrayOutputStream

/** Capability `0x0010` message types (Spec 021 section 3.3). */
object FileTransferMessageType {
    const val offer = 0x0001
    const val accept = 0x0002
    const val decline = 0x0003
    const val start = 0x0004
    const val data = 0x0005
    const val finish = 0x0006
    const val result = 0x0007
}

/** Capability-owned error / result codes `0x0101…0x010C`. */
object FileTransferErrorCode {
    const val ok = 0x0000
    const val declinedByUser = 0x0101
    const val fileTooLarge = 0x0102
    const val noSpace = 0x0103
    const val busy = 0x0104
    const val rateLimited = 0x0105
    const val hashMismatch = 0x0106
    const val ioError = 0x0107
    const val sourceUnavailable = 0x0108
    const val sizeMismatch = 0x0109
    const val batchViolation = 0x010A
    const val resumeRejected = 0x010B
    const val filesDisabled = 0x010C
}

/** `CAPS` params for `FILE_TRANSFER` (TLV, ≤ 16 bytes). */
data class FileTransferParams(
    val maxFileSize: Long,
    val maxConcurrentIncoming: Int,
    val featureFlags: Int
) {
    val resumeSupported: Boolean get() = featureFlags and FEATURE_RESUME != 0

    fun encode(): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(TAG_MAX_FILE_SIZE)
        out.write(8)
        out.writeU64(maxFileSize)
        out.write(TAG_MAX_CONCURRENT)
        out.write(1)
        out.write(maxConcurrentIncoming)
        out.write(TAG_FEATURE_FLAGS)
        out.write(1)
        out.write(featureFlags)
        return out.toByteArray()
    }

    companion object {
        const val TAG_MAX_FILE_SIZE = 0x01
        const val TAG_MAX_CONCURRENT = 0x02
        const val TAG_FEATURE_FLAGS = 0x03
        const val FEATURE_RESUME = 0x01

        val defaults = FileTransferParams(
            FileTransferLimits.maxFileSize,
            FileTransferLimits.maxConcurrentIncoming,
            FEATURE_RESUME
        )

        fun decode(data: ByteArray): FileTransferParams {
            var params = defaults
            val seen = HashSet<Int>()
            var offset = 0
            while (offset + 2 <= data.size) {
                val tag = data[offset].toInt() and 0xFF
                val length = data[offset + 1].toInt() and 0xFF
                offset += 2
                if (offset + length > data.size) break
                val value = data.copyOfRange(offset, offset + length)
                offset += length
                if (!seen.add(tag)) continue
                when (tag to length) {
                    TAG_MAX_FILE_SIZE to 8 -> params = params.copy(maxFileSize = readU64(value, 0))
                    TAG_MAX_CONCURRENT to 1 -> params = params.copy(maxConcurrentIncoming = value[0].toInt() and 0xFF)
                    TAG_FEATURE_FLAGS to 1 -> params = params.copy(featureFlags = value[0].toInt() and 0xFF)
                }
            }
            return params
        }
    }
}

/** Body of `OFFER` (Spec 021 section 3.3). */
data class FileOffer(
    val transferId: ByteArray,
    val batchId: ByteArray,
    val batchIndex: Int,
    val batchCount: Int,
    val batchTotalSize: Long,
    val fileSize: Long,
    val modifiedMillis: Long,
    val hashAlgo: Int,
    val flags: Int,
    val name: String,
    val mime: String
) {
    val resumeOfEarlierAttempt: Boolean get() = flags and RESUME_FLAG != 0

    fun encode(): ByteArray {
        val nameData = name.toByteArray(Charsets.UTF_8)
        val mimeData = mime.toByteArray(Charsets.UTF_8)
        if (transferId.size != 16 ||
            batchId.size != 8 ||
            nameData.size !in 1..255 ||
            mimeData.size > FileTransferLimits.maxMimeBytes ||
            batchCount !in 1..FileTransferLimits.maxBatchFiles ||
            batchIndex >= batchCount ||
            hashAlgo != 1
        ) {
            return ByteArray(0)
        }
        val out = ByteArrayOutputStream()
        out.write(transferId)
        out.write(batchId)
        out.writeU16(batchIndex)
        out.writeU16(batchCount)
        out.writeU64(batchTotalSize)
        out.writeU64(fileSize)
        out.writeU64(modifiedMillis)
        out.write(hashAlgo)
        out.write(flags)
        out.writeU16(nameData.size)
        out.write(nameData)
        out.write(mimeData.size)
        out.write(mimeData)
        return out.toByteArray()
    }

    override fun equals(other: Any?): Boolean =
        other is FileOffer &&
            transferId.contentEquals(other.transferId) &&
            batchId.contentEquals(other.batchId) &&
            batchIndex == other.batchIndex &&
            batchCount == other.batchCount &&
            batchTotalSize == other.batchTotalSize &&
            fileSize == other.fileSize &&
            modifiedMillis == other.modifiedMillis &&
            hashAlgo == other.hashAlgo &&
            flags == other.flags &&
            name == other.name &&
            mime == other.mime

    override fun hashCode(): Int {
        var result = transferId.contentHashCode()
        result = 31 * result + batchId.contentHashCode()
        result = 31 * result + batchIndex
        result = 31 * result + batchCount
        result = 31 * result + batchTotalSize.hashCode()
        result = 31 * result + fileSize.hashCode()
        result = 31 * result + modifiedMillis.hashCode()
        result = 31 * result + hashAlgo
        result = 31 * result + flags
        result = 31 * result + name.hashCode()
        return 31 * result + mime.hashCode()
    }

    companion object {
        const val fixedHeader = 56
        const val RESUME_FLAG = 0x01

        fun decode(body: ByteArray): FileOffer? {
            if (body.size < fixedHeader + 1) return null
            val nameLen = readU16(body, 54)
            if (nameLen !in 1..255 || body.size < fixedHeader + nameLen + 1) return null
            val mimeLen = body[fixedHeader + nameLen].toInt() and 0xFF
            if (mimeLen > FileTransferLimits.maxMimeBytes ||
                body.size != fixedHeader + nameLen + 1 + mimeLen
            ) {
                return null
            }
            val nameData = body.copyOfRange(fixedHeader, fixedHeader + nameLen)
            val mimeStart = fixedHeader + nameLen + 1
            val mimeData = body.copyOfRange(mimeStart, mimeStart + mimeLen)
            val name = try {
                Charsets.UTF_8.newDecoder()
                    .decode(java.nio.ByteBuffer.wrap(nameData))
                    .toString()
            } catch (_: java.nio.charset.CharacterCodingException) {
                return null
            }
            if (mimeLen == 0) {
                // empty mime ok
            } else {
                try {
                    Charsets.UTF_8.newDecoder()
                        .decode(java.nio.ByteBuffer.wrap(mimeData))
                        .toString()
                } catch (_: java.nio.charset.CharacterCodingException) {
                    return null
                }
            }
            val mime = if (mimeLen == 0) "" else String(mimeData, Charsets.UTF_8)
            val batchIndex = readU16(body, 24)
            val batchCount = readU16(body, 26)
            val hashAlgo = body[52].toInt() and 0xFF
            if (hashAlgo != 1 ||
                batchCount !in 1..FileTransferLimits.maxBatchFiles ||
                batchIndex >= batchCount
            ) {
                return null
            }
            return FileOffer(
                transferId = body.copyOfRange(0, 16),
                batchId = body.copyOfRange(16, 24),
                batchIndex = batchIndex,
                batchCount = batchCount,
                batchTotalSize = readU64(body, 28),
                fileSize = readU64(body, 36),
                modifiedMillis = readU64(body, 44),
                hashAlgo = hashAlgo,
                flags = body[53].toInt() and 0xFF,
                name = name,
                mime = mime
            )
        }
    }
}

data class FileAccept(
    val transferId: ByteArray,
    val resumeOffset: Long,
    val prefixHash: ByteArray?
) {
    fun encode(): ByteArray? {
        if (transferId.size != 16) return null
        if (resumeOffset == 0L) {
            if (prefixHash != null) return null
            return ByteArrayOutputStream().apply {
                write(transferId)
                writeU64(resumeOffset)
            }.toByteArray()
        }
        if (prefixHash == null || prefixHash.size != 32) return null
        return ByteArrayOutputStream().apply {
            write(transferId)
            writeU64(resumeOffset)
            write(prefixHash)
        }.toByteArray()
    }

    override fun equals(other: Any?): Boolean =
        other is FileAccept &&
            transferId.contentEquals(other.transferId) &&
            resumeOffset == other.resumeOffset &&
            when {
                prefixHash == null && other.prefixHash == null -> true
                prefixHash != null && other.prefixHash != null -> prefixHash.contentEquals(other.prefixHash)
                else -> false
            }

    override fun hashCode(): Int {
        var result = transferId.contentHashCode()
        result = 31 * result + resumeOffset.hashCode()
        result = 31 * result + (prefixHash?.contentHashCode() ?: 0)
        return result
    }

    companion object {
        fun decode(body: ByteArray): FileAccept? {
            if (body.size != 24 && body.size != 56) return null
            val transferId = body.copyOfRange(0, 16)
            val offset = readU64(body, 16)
            if (offset == 0L) {
                if (body.size != 24) return null
                return FileAccept(transferId, 0, null)
            }
            if (body.size != 56) return null
            return FileAccept(transferId, offset, body.copyOfRange(24, 56))
        }
    }
}

data class FileDecline(val code: Int) {
    fun encode(): ByteArray = ByteArrayOutputStream().apply { writeU16(code) }.toByteArray()

    companion object {
        fun decode(body: ByteArray): FileDecline? {
            if (body.size != 2) return null
            return FileDecline(readU16(body, 0))
        }
    }
}

data class FileStart(val offset: Long) {
    fun encode(): ByteArray = ByteArrayOutputStream().apply { writeU64(offset) }.toByteArray()

    companion object {
        fun decode(body: ByteArray): FileStart? {
            if (body.size != 8) return null
            return FileStart(readU64(body, 0))
        }
    }
}

data class FileFinish(
    val totalSize: Long,
    val hashAlgo: Int = 1,
    val sha256: ByteArray
) {
    fun encode(): ByteArray? {
        if (hashAlgo != 1 || sha256.size != 32) return null
        return ByteArrayOutputStream().apply {
            writeU64(totalSize)
            write(hashAlgo)
            write(sha256)
        }.toByteArray()
    }

    override fun equals(other: Any?): Boolean =
        other is FileFinish &&
            totalSize == other.totalSize &&
            hashAlgo == other.hashAlgo &&
            sha256.contentEquals(other.sha256)

    override fun hashCode(): Int {
        var result = totalSize.hashCode()
        result = 31 * result + hashAlgo
        return 31 * result + sha256.contentHashCode()
    }

    companion object {
        fun decode(body: ByteArray): FileFinish? {
            if (body.size != 41 || body[8].toInt() and 0xFF != 1) return null
            return FileFinish(
                totalSize = readU64(body, 0),
                hashAlgo = body[8].toInt() and 0xFF,
                sha256 = body.copyOfRange(9, 41)
            )
        }
    }
}

data class FileResult(val code: Int) {
    fun encode(): ByteArray = ByteArrayOutputStream().apply { writeU16(code) }.toByteArray()

    companion object {
        fun decode(body: ByteArray): FileResult? {
            if (body.size != 2) return null
            return FileResult(readU16(body, 0))
        }
    }
}

/** Helpers for building `DATA` bodies and control messages. */
object FileTransferCodec {
    fun encodeData(chunk: ByteArray): ByteArray? {
        if (chunk.size !in 1..FileTransferLimits.chunkSize) return null
        return chunk
    }

    fun offerMessage(streamId: Long, offer: FileOffer): ControlMessage =
        ControlMessage(
            ControlFlags.MUST_UNDERSTAND,
            ControlCapabilityId.FILE_TRANSFER,
            FileTransferMessageType.offer,
            streamId,
            offer.encode()
        )

    fun dataMessage(streamId: Long, chunk: ByteArray): ControlMessage? {
        val body = encodeData(chunk) ?: return null
        return ControlMessage(
            ControlFlags.FLOW_CONTROLLED,
            ControlCapabilityId.FILE_TRANSFER,
            FileTransferMessageType.data,
            streamId,
            body
        )
    }
}

internal fun readU64(bytes: ByteArray, offset: Int): Long {
    var value = 0L
    for (index in 0 until 8) {
        value = (value shl 8) or (bytes[offset + index].toLong() and 0xFF)
    }
    return value
}

private fun ByteArrayOutputStream.writeU16(value: Int) {
    write((value shr 8) and 0xFF)
    write(value and 0xFF)
}

private fun ByteArrayOutputStream.writeU64(value: Long) {
    for (shift in 56 downTo 0 step 8) {
        write(((value shr shift) and 0xFF).toInt())
    }
}
