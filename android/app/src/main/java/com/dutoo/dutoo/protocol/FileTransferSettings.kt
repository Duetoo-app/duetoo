package com.dutoo.dutoo.protocol

/** Per-device Files On/Off store (own consent store; no TrustRecord change). */
class FileTransferSettings(
    private val store: FileTransferSettingsStore,
    private var trustLookup: (ByteArray) -> TrustRecord? = { null }
) {
    fun setTrustLookup(lookup: (ByteArray) -> TrustRecord?) {
        trustLookup = lookup
    }

    /** Effective Files setting; missing or stale epoch ⇒ On. */
    fun isEnabled(deviceId: ByteArray): Boolean {
        val stamped = store.load(deviceId) ?: return true
        return stamped.value(trustLookup(deviceId)) ?: true
    }

    fun setEnabled(enabled: Boolean, deviceId: ByteArray, epoch: TrustEpoch) {
        store.save(deviceId, enabled, epoch)
    }

    fun forget(deviceId: ByteArray) {
        store.remove(deviceId)
    }
}

/** In-memory settings store for tests. */
class InMemoryFileTransferSettingsStore : FileTransferSettingsStore {
    private val values = HashMap<ByteArrayKey, TrustEpochStamped<Boolean>>()

    override fun load(deviceId: ByteArray): TrustEpochStamped<Boolean>? =
        values[ByteArrayKey(deviceId)]

    override fun save(deviceId: ByteArray, enabled: Boolean, epoch: TrustEpoch) {
        values[ByteArrayKey(deviceId)] = TrustEpochStamped(enabled, epoch)
    }

    override fun remove(deviceId: ByteArray) {
        values.remove(ByteArrayKey(deviceId))
    }

    private data class ByteArrayKey(private val bytes: ByteArray) {
        override fun equals(other: Any?): Boolean =
            other is ByteArrayKey && bytes.contentEquals(other.bytes)
        override fun hashCode(): Int = bytes.contentHashCode()
    }
}
