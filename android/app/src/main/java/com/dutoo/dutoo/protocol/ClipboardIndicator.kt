package com.dutoo.dutoo.protocol

enum class ClipboardDirection { MAC_TO_DEVICE, DEVICE_TO_MAC }

/** Content-free indicator events. Never carries clipboard text. */
sealed class ClipboardIndicatorEvent {
    data class Synced(val direction: ClipboardDirection, val byteCount: Int) : ClipboardIndicatorEvent()
    data class Skipped(val reason: ClipboardSkipReason) : ClipboardIndicatorEvent()
    data class Result(val code: Int) : ClipboardIndicatorEvent()
    object ChannelUnavailable : ClipboardIndicatorEvent()
    object PromptNeeded : ClipboardIndicatorEvent()
}

object ClipboardIndicatorCopy {
    fun toast(event: ClipboardIndicatorEvent): String = when (event) {
        is ClipboardIndicatorEvent.Synced -> when (event.direction) {
            ClipboardDirection.MAC_TO_DEVICE -> "Copied from Mac"
            ClipboardDirection.DEVICE_TO_MAC -> "Sent to Mac"
        }
        is ClipboardIndicatorEvent.Skipped -> when (event.reason) {
            ClipboardSkipReason.SENSITIVE -> "Skipped (sensitive)"
            ClipboardSkipReason.TOO_LARGE -> "Too large"
            else -> "Skipped"
        }
        is ClipboardIndicatorEvent.Result -> "Clipboard result ${event.code}"
        ClipboardIndicatorEvent.ChannelUnavailable -> "Clipboard unavailable"
        ClipboardIndicatorEvent.PromptNeeded -> "Clipboard permission"
    }
}
