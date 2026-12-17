package com.dutoo.dutoo

/** Why [SessionLeasePolicy] decided to close. */
enum class SessionCloseCause {
    UserDisconnect,
    Revoked,
    HostEnded,
    UiDismissed,
    DetachedGrace
}

sealed interface SessionLeaseDecision {
    object Keep : SessionLeaseDecision

    /** Nothing holds the session; it closes in [remainingMs] unless something attaches. */
    data class KeepForGrace(val remainingMs: Long) : SessionLeaseDecision

    data class Close(val cause: SessionCloseCause) : SessionLeaseDecision
}

/**
 * Pure rule for how long an Android session stays open (Spec 020 §4.11.3).
 * Replaces the lifecycle inputs of the old `ReceiverExitPolicy`.
 */
object SessionLeasePolicy {
    const val DETACHED_GRACE_MS: Long = 30_000L

    @Suppress("LongParameterList", "UNUSED_PARAMETER")
    fun decide(
        leases: Set<SessionLeaseKind>,
        observerAttached: Boolean,
        userDisconnect: Boolean = false,
        endedByHost: Boolean = false,
        revoked: Boolean = false,
        detachedForMs: Long = 0L,
        uiDismissed: Boolean = false,
        graceMs: Long = DETACHED_GRACE_MS
    ): SessionLeaseDecision = SessionLeaseDecision.Keep

    @Suppress("LongParameterList")
    fun shouldClose(
        leases: Set<SessionLeaseKind>,
        observerAttached: Boolean,
        userDisconnect: Boolean = false,
        endedByHost: Boolean = false,
        revoked: Boolean = false,
        detachedForMs: Long = 0L,
        uiDismissed: Boolean = false,
        graceMs: Long = DETACHED_GRACE_MS
    ): Boolean = decide(
        leases,
        observerAttached,
        userDisconnect,
        endedByHost,
        revoked,
        detachedForMs,
        uiDismissed,
        graceMs
    ) is SessionLeaseDecision.Close
}
