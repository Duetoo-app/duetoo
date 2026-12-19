package com.dutoo.dutoo.protocol

/** Identifies one pairing of a device; re-pair after Forget gets a new epoch. */
data class TrustEpoch(val rawValue: Long) {
    constructor(value: Int) : this(value.toLong())
}

/** Minimal trust row for epoch lookup (host-side model subset). */
data class TrustRecord(
    val deviceId: ByteArray,
    val devicePub: ByteArray,
    val name: String,
    val permission: Int,
    val createdAt: Long
) {
    val epoch: TrustEpoch get() = TrustEpoch(createdAt)

    override fun equals(other: Any?): Boolean =
        other is TrustRecord &&
            deviceId.contentEquals(other.deviceId) &&
            devicePub.contentEquals(other.devicePub) &&
            name == other.name &&
            permission == other.permission &&
            createdAt == other.createdAt

    override fun hashCode(): Int {
        var result = deviceId.contentHashCode()
        result = 31 * result + devicePub.contentHashCode()
        result = 31 * result + name.hashCode()
        result = 31 * result + permission
        return 31 * result + createdAt.hashCode()
    }
}

object TrustEpochPolicy {
    fun isCurrent(epoch: TrustEpoch, record: TrustRecord?): Boolean =
        record?.epoch == epoch
}

data class TrustEpochStamped<Value>(
    val value: Value,
    val epoch: TrustEpoch
) {
    fun value(record: TrustRecord?): Value? =
        if (TrustEpochPolicy.isCurrent(epoch, record)) value else null
}
