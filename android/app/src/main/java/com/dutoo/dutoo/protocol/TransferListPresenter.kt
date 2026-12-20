package com.dutoo.dutoo.protocol

import java.util.Locale

data class TransferListRow(
    val title: String,
    val subtitle: String,
    val progress: Double,
    val canCancel: Boolean,
    val canReveal: Boolean
)

/** Formats transfer snapshots for UI lists (pure). */
object TransferListPresenter {
    fun rows(snapshots: List<TransferSnapshot>, speedBytesPerSec: Double = 0.0): List<TransferListRow> =
        snapshots.map { snap ->
            val subtitle = when (val state = snap.state) {
                TransferState.AwaitingConsent -> "Waiting…"
                TransferState.Transferring, TransferState.Accepted ->
                    if (speedBytesPerSec > 0) formatSpeed(speedBytesPerSec) else "Transferring…"
                TransferState.Verifying -> "Verifying…"
                TransferState.Completed -> "Done"
                TransferState.Declined -> "Declined"
                TransferState.Cancelled -> "Cancelled"
                TransferState.Interrupted -> "Interrupted"
                is TransferState.Failed -> failureLabel(state.code)
                TransferState.Offered -> "Offered"
            }
            val canCancel = when (snap.state) {
                TransferState.AwaitingConsent, TransferState.Accepted, TransferState.Transferring,
                TransferState.Verifying, TransferState.Offered -> true
                else -> false
            }
            TransferListRow(
                title = snap.sanitizedName,
                subtitle = subtitle,
                progress = snap.progress,
                canCancel = canCancel,
                canReveal = snap.state == TransferState.Completed && snap.direction == ControlPolicyDirection.INBOUND
            )
        }

    private fun formatSpeed(bytesPerSec: Double): String = when {
        bytesPerSec >= 1_000_000 -> String.format(Locale.US, "%.1f MB/s", bytesPerSec / 1_000_000)
        bytesPerSec >= 1_000 -> String.format(Locale.US, "%.0f KB/s", bytesPerSec / 1_000)
        else -> String.format(Locale.US, "%.0f B/s", bytesPerSec)
    }

    private fun failureLabel(code: Int): String = when (code) {
        FileTransferErrorCode.noSpace -> "Out of space"
        FileTransferErrorCode.fileTooLarge -> "File too large"
        FileTransferErrorCode.hashMismatch, FileTransferErrorCode.sizeMismatch -> "Failed — send again"
        FileTransferErrorCode.sourceUnavailable -> "File changed while sending"
        else -> "Failed"
    }
}

data class FileDropTargetRow(
    val deviceId: ByteArray,
    val title: String,
    val enabled: Boolean,
    val detail: String
) {
    override fun equals(other: Any?): Boolean =
        other is FileDropTargetRow &&
            deviceId.contentEquals(other.deviceId) &&
            title == other.title &&
            enabled == other.enabled &&
            detail == other.detail

    override fun hashCode(): Int {
        var result = deviceId.contentHashCode()
        result = 31 * result + title.hashCode()
        result = 31 * result + enabled.hashCode()
        return 31 * result + detail.hashCode()
    }
}

/** Mac drop-panel targets (pure). */
object FileDropTargetsPresenter {
    fun rows(
        devices: List<DeviceDropTarget>
    ): List<FileDropTargetRow> {
        val rows = ArrayList<FileDropTargetRow>()
        for (device in devices) {
            when {
                !device.hasCapability -> rows.add(
                    FileDropTargetRow(
                        deviceId = device.id,
                        title = device.name,
                        enabled = false,
                        detail = "Update Duetoo on ${device.name} to send files"
                    )
                )
                !device.filesEnabled -> rows.add(
                    FileDropTargetRow(
                        deviceId = device.id,
                        title = device.name,
                        enabled = false,
                        detail = "Files Off"
                    )
                )
                else -> rows.add(
                    FileDropTargetRow(
                        deviceId = device.id,
                        title = device.name,
                        enabled = true,
                        detail = "Drop files here"
                    )
                )
            }
        }
        val capable = rows.count { it.enabled }
        if (capable >= 2) {
            rows.add(
                0,
                FileDropTargetRow(
                    deviceId = ByteArray(0),
                    title = "All devices",
                    enabled = true,
                    detail = "Drop to send to every device"
                )
            )
        }
        return rows
    }

    data class DeviceDropTarget(
        val id: ByteArray,
        val name: String,
        val hasCapability: Boolean,
        val filesEnabled: Boolean
    )
}
