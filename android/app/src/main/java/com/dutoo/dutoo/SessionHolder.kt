package com.dutoo.dutoo

import kotlinx.coroutines.CoroutineScope

/**
 * Process-scoped owner of the one Android session (Spec 020 S0).
 * Skeleton for the red phase; behaviour follows in the green commit.
 */
@Suppress("UNUSED_PARAMETER", "TooManyFunctions")
class SessionHolder(
    scope: CoroutineScope,
    transportFactory: SessionTransportFactory,
    clock: SessionClock,
    scheduler: SessionScheduler,
    graceMs: Long = SessionLeasePolicy.DETACHED_GRACE_MS
) {
    val state: SessionState get() = SessionState.Idle

    val droppedVideoFrames: Int get() = 0

    fun connect(endpoint: SessionEndpoint, hello: HelloMessage): Unit = TODO()

    fun disconnect(reason: SessionEndReason = SessionEndReason.UserDisconnect): Unit = TODO()

    fun acquire(kind: SessionLeaseKind): SessionLease = TODO()

    fun attach(observer: SessionObserver): Unit = TODO()

    fun detach(observer: SessionObserver, dismissed: Boolean): Unit = TODO()

    fun writeTouch(event: TouchEvent): Unit = TODO()
}
