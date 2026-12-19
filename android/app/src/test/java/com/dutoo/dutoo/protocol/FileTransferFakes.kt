package com.dutoo.dutoo.protocol

import java.io.IOException
import java.security.MessageDigest

class FakeHasher : IncrementalHasher {
    private val digest = MessageDigest.getInstance("SHA-256")

    override fun update(data: ByteArray) {
        digest.update(data)
    }

    override fun finalize(): ByteArray = digest.digest()
}

class FakeHasherFactory : IncrementalHasherFactory {
    override fun make(): IncrementalHasher = FakeHasher()
}

class MemoryFileSource(
    var payload: ByteArray,
    override var modifiedMillis: Long = 1
) : FileSource {
    var sizeOverride: Long? = null
    var failRead = false
    var changed = false

    override val size: Long get() = sizeOverride ?: payload.size.toLong()

    override fun read(offset: Long, length: Int): ByteArray {
        if (failRead) throw IOException("read failed")
        val start = offset.toInt()
        val end = minOf(payload.size, start + length)
        if (start > payload.size) return ByteArray(0)
        return payload.copyOfRange(start, end)
    }

    override fun stillMatches(size: Long, modifiedMillis: Long): Boolean =
        !changed && size == this.size && modifiedMillis == this.modifiedMillis
}

class MemoryFileSink : FileSink {
    var bytes = ByteArray(0)
    override var durableOffset: Long = 0
    var publishedName: String? = null
    var aborted = false
    var failWrite = false
    var failPublish = false
    var deferredWrite: (() -> Unit)? = null

    override fun create(nameHint: String, transferId: ByteArray) {
        bytes = ByteArray(0)
        durableOffset = 0
        publishedName = null
        aborted = false
    }

    override fun write(offset: Long, chunk: ByteArray) {
        if (failWrite) throw IOException("write failed")
        deferredWrite?.let { cb ->
            deferredWrite = null
            cb()
        }
        val start = offset.toInt()
        if (bytes.size < start + chunk.size) {
            bytes = bytes.copyOf(start + chunk.size)
        }
        chunk.copyInto(bytes, start)
        durableOffset = bytes.size.toLong()
    }

    override fun truncate(toOffset: Long) {
        if (toOffset < bytes.size) {
            bytes = bytes.copyOfRange(0, toOffset.toInt())
        }
        durableOffset = toOffset
    }

    override fun publish(finalName: String): String {
        if (failPublish) throw IOException("publish failed")
        publishedName = finalName
        return finalName
    }

    override fun abort() {
        aborted = true
        bytes = ByteArray(0)
        durableOffset = 0
    }

    override fun reopen(bytesDurable: Long) {
        durableOffset = minOf(bytesDurable, bytes.size.toLong())
    }

    override fun readPrefix(length: Long): ByteArray =
        bytes.copyOfRange(0, minOf(length.toInt(), bytes.size))
}

class FixedFreeSpace(private val bytes: Long) : FreeSpaceProbe {
    override fun availableBytes(): Long = bytes
}

class RecordingPrompter : ConsentPrompter {
    var lastRespond: ((ConsentDecision) -> Unit)? = null
    var cancelled = false

    override fun prompt(
        deviceLabel: String,
        sanitizedNames: List<String>,
        fileCount: Int,
        totalSize: Long,
        risky: Boolean,
        now: Long,
        respond: (ConsentDecision) -> Unit
    ) {
        lastRespond = respond
    }

    override fun cancelPrompt() {
        cancelled = true
    }
}

class FixedClock(var ms: Long) : TransferClock {
    override fun nowMs(): Long = ms
}

class ToggleVideoHealth : VideoHealthSource {
    var unhealthy = false
    override fun isUnhealthy(now: Long): Boolean = unhealthy
}
