package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.ClientAuthState
import com.dutoo.dutoo.protocol.PairingUiState

/**
 * Pure decisions for the post-approval "waiting for stream" overlay (FR-096).
 */
object WaitingForStreamPolicy {
    fun shouldShowAfterHack(
        millisSinceConfigured: Long,
        receivedVideoFrame: Boolean,
        delayMs: Long = PairingUiState.WAITING_FOR_STREAM_OVERLAY_MS
    ): Boolean {
        if (receivedVideoFrame) return false
        return millisSinceConfigured >= delayMs
    }

    fun shouldShowOnApproved(
        state: ClientAuthState,
        streamConfigured: Boolean,
        receivedVideoFrame: Boolean
    ): Boolean {
        if (state != ClientAuthState.Approved) return false
        if (receivedVideoFrame || streamConfigured) return false
        return true
    }
}
