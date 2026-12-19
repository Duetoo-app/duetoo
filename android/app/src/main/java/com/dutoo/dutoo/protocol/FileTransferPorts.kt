@file:Suppress("LongParameterList")

package com.dutoo.dutoo.protocol

/** Incremental SHA-256 over streaming file bytes. */
interface IncrementalHasher {
    fun update(data: ByteArray)
    fun finalize(): ByteArray
}

interface IncrementalHasherFactory {
    fun make(): IncrementalHasher
}

/** Readable file source for the sender. */
interface FileSource {
    val size: Long
    val modifiedMillis: Long

    @Throws(Exception::class)
    fun read(offset: Long, length: Int): ByteArray
    fun stillMatches(size: Long, modifiedMillis: Long): Boolean
}

/** Writable partial + publish seam for the receiver. */
interface FileSink {
    val durableOffset: Long

    @Throws(Exception::class)
    fun create(nameHint: String, transferId: ByteArray)

    @Throws(Exception::class)
    fun write(offset: Long, bytes: ByteArray)

    @Throws(Exception::class)
    fun truncate(toOffset: Long)

    @Throws(Exception::class)
    fun publish(finalName: String): String
    fun abort()

    @Throws(Exception::class)
    fun reopen(bytesDurable: Long)

    @Throws(Exception::class)
    fun readPrefix(length: Long): ByteArray
}

interface FreeSpaceProbe {
    fun availableBytes(): Long
}

enum class ConsentDecision { ACCEPT, DECLINE, TIMEOUT }

interface ConsentPrompter {
    fun prompt(
        deviceLabel: String,
        sanitizedNames: List<String>,
        fileCount: Int,
        totalSize: Long,
        risky: Boolean,
        now: Long,
        respond: (ConsentDecision) -> Unit
    )
    fun cancelPrompt()
}

interface TransferClock {
    fun nowMs(): Long
}

interface VideoHealthSource {
    fun isUnhealthy(now: Long): Boolean
}

interface FileTransferSettingsStore {
    fun load(deviceId: ByteArray): TrustEpochStamped<Boolean>?
    fun save(deviceId: ByteArray, enabled: Boolean, epoch: TrustEpoch)
    fun remove(deviceId: ByteArray)
}

interface JournalStore {
    fun loadAll(): List<FileTransferJournalEntry>
    fun upsert(entry: FileTransferJournalEntry)
    fun remove(transferId: ByteArray)
    fun removeAll(forDeviceId: ByteArray)
}
