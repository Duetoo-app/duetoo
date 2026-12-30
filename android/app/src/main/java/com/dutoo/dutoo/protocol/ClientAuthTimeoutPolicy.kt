package com.dutoo.dutoo.protocol

/**
 * Pure decisions for client-side pairing waits so Connecting / WaitingForMac
 * never hang forever when the host never answers (multi-device busy, etc.).
 *
 * Manual waits use the host pending-request window (125 s, Spec 019).
 * Auto-reconnect aborts after 8 s so a forgotten host cannot raise a SAS
 * screen or burn the full prompt budget (FR-020-16).
 */
object ClientAuthTimeoutPolicy {
    /** Align with host pending-request TTL after Spec 019. */
    const val WAITING_FOR_HOST_MS: Long = 125_000L

    /** Auto mode: wait at most this long for CHALLENGE after IDENT. */
    const val AUTO_CHALLENGE_MS: Long = 8_000L

    const val TIMEOUT_MESSAGE: String =
        "Timed out waiting for the host. Try again."

    fun waitingForHostMs(intent: AuthIntent): Long = when (intent) {
        AuthIntent.Manual -> WAITING_FOR_HOST_MS
        AuthIntent.AutoReconnect -> AUTO_CHALLENGE_MS
    }

    fun shouldFail(
        state: ClientAuthState,
        elapsedMs: Long,
        intent: AuthIntent = AuthIntent.Manual
    ): Boolean {
        if (elapsedMs < waitingForHostMs(intent)) return false
        return when (state) {
            ClientAuthState.Connecting,
            ClientAuthState.WaitingForMac -> true
            else -> false
        }
    }
}
