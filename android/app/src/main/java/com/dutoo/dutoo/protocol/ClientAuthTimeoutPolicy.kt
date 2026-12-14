package com.dutoo.dutoo.protocol

/**
 * Pure decisions for client-side pairing waits so Connecting / WaitingForMac
 * never hang forever when the host never answers (multi-device busy, etc.).
 */
object ClientAuthTimeoutPolicy {
    /** Align with host pending-request TTL (60s). */
    const val WAITING_FOR_HOST_MS: Long = 60_000L

    const val TIMEOUT_MESSAGE: String =
        "Timed out waiting for the host. Try again."

    fun shouldFail(state: ClientAuthState, elapsedMs: Long): Boolean {
        if (elapsedMs < WAITING_FOR_HOST_MS) return false
        return when (state) {
            ClientAuthState.Connecting,
            ClientAuthState.WaitingForMac -> true
            else -> false
        }
    }
}
