package com.dutoo.dutoo.protocol

/** Lifecycle of one file transfer (Spec 021 key entities). */
sealed class TransferState {
    object Offered : TransferState()
    object AwaitingConsent : TransferState()
    object Accepted : TransferState()
    object Transferring : TransferState()
    object Verifying : TransferState()
    object Completed : TransferState()
    object Declined : TransferState()
    object Cancelled : TransferState()
    object Interrupted : TransferState()
    data class Failed(val code: Int) : TransferState()
}

data class TransferSnapshot(
    val transferId: ByteArray,
    val streamId: Long,
    val sanitizedName: String,
    val fileSize: Long,
    val bytesTransferred: Long,
    val state: TransferState,
    val direction: ControlPolicyDirection,
    val batchIndex: Int,
    val batchCount: Int
) {
    val progress: Double
        get() = when {
            fileSize > 0 -> minOf(1.0, bytesTransferred.toDouble() / fileSize.toDouble())
            state == TransferState.Completed -> 1.0
            else -> 0.0
        }

    override fun equals(other: Any?): Boolean =
        other is TransferSnapshot &&
            transferId.contentEquals(other.transferId) &&
            streamId == other.streamId &&
            sanitizedName == other.sanitizedName &&
            fileSize == other.fileSize &&
            bytesTransferred == other.bytesTransferred &&
            state == other.state &&
            direction == other.direction &&
            batchIndex == other.batchIndex &&
            batchCount == other.batchCount

    override fun hashCode(): Int {
        var result = transferId.contentHashCode()
        result = 31 * result + streamId.hashCode()
        result = 31 * result + sanitizedName.hashCode()
        result = 31 * result + fileSize.hashCode()
        result = 31 * result + bytesTransferred.hashCode()
        result = 31 * result + state.hashCode()
        result = 31 * result + direction.hashCode()
        result = 31 * result + batchIndex
        return 31 * result + batchCount
    }
}
