package com.dutoo.dutoo.protocol

/** Durable resume journal entry (Spec 021 section 4.5). */
data class FileTransferJournalEntry(
    val deviceId: ByteArray,
    val transferId: ByteArray,
    val batchId: ByteArray,
    val batchIndex: Int,
    val batchCount: Int,
    val batchTotalSize: Long,
    val sanitizedName: String,
    val fileSize: Long,
    val bytesDurable: Long,
    val createdAtMs: Long
) {
    fun isExpired(now: Long): Boolean = now - createdAtMs >= FileTransferLimits.journalTtlMs

    override fun equals(other: Any?): Boolean =
        other is FileTransferJournalEntry &&
            deviceId.contentEquals(other.deviceId) &&
            transferId.contentEquals(other.transferId) &&
            batchId.contentEquals(other.batchId) &&
            batchIndex == other.batchIndex &&
            batchCount == other.batchCount &&
            batchTotalSize == other.batchTotalSize &&
            sanitizedName == other.sanitizedName &&
            fileSize == other.fileSize &&
            bytesDurable == other.bytesDurable &&
            createdAtMs == other.createdAtMs

    override fun hashCode(): Int {
        var result = deviceId.contentHashCode()
        result = 31 * result + transferId.contentHashCode()
        result = 31 * result + batchId.contentHashCode()
        result = 31 * result + batchIndex
        result = 31 * result + batchCount
        result = 31 * result + batchTotalSize.hashCode()
        result = 31 * result + fileSize.hashCode()
        result = 31 * result + bytesDurable.hashCode()
        return 31 * result + createdAtMs.hashCode()
    }
}

class InMemoryJournalStore : JournalStore {
    private val entries = HashMap<ByteArrayKey, FileTransferJournalEntry>()

    override fun loadAll(): List<FileTransferJournalEntry> = entries.values.toList()

    override fun upsert(entry: FileTransferJournalEntry) {
        entries[ByteArrayKey(entry.transferId)] = entry
    }

    override fun remove(transferId: ByteArray) {
        entries.remove(ByteArrayKey(transferId))
    }

    override fun removeAll(forDeviceId: ByteArray) {
        entries.entries.removeAll { (_, entry) -> entry.deviceId.contentEquals(forDeviceId) }
    }

    fun entry(transferId: ByteArray): FileTransferJournalEntry? =
        entries[ByteArrayKey(transferId)]

    private data class ByteArrayKey(private val bytes: ByteArray) {
        override fun equals(other: Any?): Boolean =
            other is ByteArrayKey && bytes.contentEquals(other.bytes)
        override fun hashCode(): Int = bytes.contentHashCode()
    }
}
