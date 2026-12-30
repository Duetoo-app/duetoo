package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.ClientAuthState
import com.dutoo.dutoo.protocol.DevicePermission
import com.dutoo.dutoo.protocol.PairingUiState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import java.util.concurrent.atomic.AtomicInteger

/**
 * Process-scoped owner of the one Android session (Spec 020 §3.7, slice S0).
 *
 * It owns the transport (socket, auth machine, read loop) and the single
 * touch writer. `DisplayActivity` is only an observer: it attaches a surface
 * and detaches when it stops. The session stays open while the observer is
 * attached or any [SessionLease] is held, and closes by [SessionLeasePolicy]
 * otherwise. The holder has no reconnect logic; that belongs to the
 * auto-connect controller (FR-020-75).
 */
@Suppress("TooManyFunctions")
class SessionHolder(
    private val scope: CoroutineScope,
    private val transportFactory: SessionTransportFactory,
    private val clock: SessionClock,
    private val scheduler: SessionScheduler,
    private val graceMs: Long = SessionLeasePolicy.DETACHED_GRACE_MS
) {
    private val lock = Any()
    private val writeLock = Any()
    private val dropped = AtomicInteger()

    @Volatile
    private var generation = 0

    @Volatile
    private var transport: SessionTransport? = null

    @Volatile
    private var observer: SessionObserver? = null

    @Volatile
    var state: SessionState = SessionState.Idle
        private set

    private val leases = mutableListOf<LeaseHandle>()
    private var lastPairingUi: PairingUiState? = null
    private var lastConfig: HandshakeReply.Config? = null
    private var uiDismissed = false
    private var idleSince: Long? = null
    private var cancelGraceTimer: (() -> Unit)? = null

    /** Video frames discarded without decoding because no observer was attached. */
    val droppedVideoFrames: Int get() = dropped.get()

    /**
     * Starts a session, or reuses the live one when it already targets
     * [endpoint] (an Activity recreate or a second launch for the same host).
     * Any session to another endpoint is closed first.
     */
    fun connect(endpoint: SessionEndpoint, hello: HelloMessage) {
        val previous: SessionTransport?
        val connectGeneration: Int
        synchronized(lock) {
            if (state.liveEndpoint == endpoint) return
            previous = transport
            transport = null
            generation += 1
            connectGeneration = generation
            lastPairingUi = null
            lastConfig = null
            uiDismissed = false
            idleSince = null
            cancelGrace()
            state = SessionState.Connecting(endpoint)
        }
        previous?.disconnect()
        scope.launch { run(connectGeneration, endpoint, hello) }
        evaluate()
    }

    /** Ends the live session now, whatever leases are held. No-op when none is live. */
    fun disconnect(reason: SessionEndReason = SessionEndReason.UserDisconnect) {
        val effects = synchronized(lock) {
            if (isLive(state)) endLocked(reason) else null
        }
        effects?.run()
    }

    /** Keeps the session open until the returned lease is released. */
    fun acquire(kind: SessionLeaseKind): SessionLease {
        val handle = LeaseHandle(kind)
        synchronized(lock) { leases += handle }
        evaluate()
        return handle
    }

    /**
     * Attaches the UI that draws the session, replacing any earlier observer.
     * The current pairing UI, stream config or end reason is replayed first.
     */
    fun attach(newObserver: SessionObserver) {
        synchronized(lock) {
            uiDismissed = false
            idleSince = null
            cancelGrace()
            when (val current = state) {
                is SessionState.Ended -> newObserver.onEnded(current.reason)
                else -> {
                    lastPairingUi?.let(newObserver::onPairingUi)
                    lastConfig?.let(newObserver::onConfigured)
                }
            }
            observer = newObserver
        }
    }

    /**
     * Detaches [oldObserver]. [dismissed] means the user left the screen for
     * good, so the session closes at once unless a lease holds it; otherwise
     * the session survives for the detached grace (rotation, screen off).
     */
    fun detach(oldObserver: SessionObserver, dismissed: Boolean) {
        synchronized(lock) {
            val current = observer
            if (current != null && current !== oldObserver) return
            observer = null
            uiDismissed = uiDismissed || dismissed
        }
        evaluate()
    }

    /** The only writer of touch input; serialised so sealed records keep wire order. */
    fun writeTouch(event: TouchEvent) {
        val target = transport
        if (target == null || state !is SessionState.Streaming) return
        synchronized(writeLock) { target.writeTouch(event) }
    }

    /** Spec 021 — offer local files when file-transfer is negotiated and streaming. */
    fun offerFiles(
        files: List<Triple<com.dutoo.dutoo.protocol.FileSource, String, String>>
    ): Boolean {
        val target = transport
        if (target == null || state !is SessionState.Streaming) return false
        return synchronized(writeLock) { target.offerFiles(files) }
    }

    private suspend fun run(runGeneration: Int, endpoint: SessionEndpoint, hello: HelloMessage) {
        val created = try {
            transportFactory.create(endpoint)
        } catch (error: CancellationException) {
            throw error
        } catch (@Suppress("TooGenericExceptionCaught") error: Exception) {
            finish(runGeneration, SessionEndReason.Failure(error.message))
            return
        }
        val stale = synchronized(lock) {
            if (runGeneration != generation || state is SessionState.Ended) {
                true
            } else {
                transport = created
                false
            }
        }
        if (stale) {
            created.disconnect()
            return
        }
        try {
            created.connect(
                hello = hello,
                onConfigured = { onConfigured(runGeneration, it) },
                onVideoFrame = { onVideoFrame(runGeneration, it) },
                onPairingUi = { onPairingUi(runGeneration, it) }
            )
            finish(runGeneration, SessionEndReason.HostClosed)
        } catch (error: CancellationException) {
            throw error
        } catch (@Suppress("TooGenericExceptionCaught") error: Exception) {
            finish(runGeneration, SessionEndReason.Failure(error.message))
        }
    }

    private fun onPairingUi(runGeneration: Int, ui: PairingUiState) {
        val target = synchronized(lock) {
            if (runGeneration != generation || state is SessionState.Ended) return
            lastPairingUi = ui
            state = when (val current = state) {
                is SessionState.Streaming ->
                    if (ui.state == ClientAuthState.Approved) {
                        current.copy(permission = ui.permission, displayMode = ui.displayMode)
                    } else {
                        current
                    }
                else -> SessionState.Authenticating(current.liveEndpoint ?: return, ui)
            }
            observer
        }
        target?.onPairingUi(ui)
    }

    private fun onConfigured(runGeneration: Int, config: HandshakeReply.Config) {
        val target = synchronized(lock) {
            if (runGeneration != generation || state is SessionState.Ended) return
            lastConfig = config
            state = SessionState.Streaming(
                endpoint = state.liveEndpoint ?: return,
                config = config,
                permission = lastPairingUi?.permission ?: DevicePermission.VIEW_ONLY,
                displayMode = lastPairingUi?.displayMode
            )
            observer
        }
        target?.onConfigured(config)
    }

    private fun onVideoFrame(runGeneration: Int, frame: ByteArray) {
        if (runGeneration != generation) return
        val target = observer
        if (target == null) {
            dropped.incrementAndGet()
        } else {
            target.onVideoFrame(frame)
        }
    }

    private fun finish(runGeneration: Int, reason: SessionEndReason) {
        val effects = synchronized(lock) {
            if (runGeneration != generation || state is SessionState.Ended) null else endLocked(reason)
        }
        effects?.run()
    }

    private fun evaluate() {
        val effects = synchronized(lock) { evaluateLocked() }
        effects?.run()
    }

    private fun evaluateLocked(): EndEffects? {
        if (!isLive(state)) {
            cancelGrace()
            return null
        }
        val now = clock.nowMs()
        val since = idleSince
        val decision = SessionLeasePolicy.decide(
            leases = leases.mapTo(mutableSetOf()) { it.kind },
            observerAttached = observer != null,
            detachedForMs = if (since == null) 0L else now - since,
            uiDismissed = uiDismissed,
            graceMs = graceMs
        )
        return when (decision) {
            is SessionLeaseDecision.Close -> endLocked(decision.cause.endReason)
            is SessionLeaseDecision.KeepForGrace -> {
                if (since == null) idleSince = now
                if (cancelGraceTimer == null) scheduleGrace(decision.remainingMs)
                null
            }
            SessionLeaseDecision.Keep -> {
                idleSince = null
                cancelGrace()
                null
            }
        }
    }

    private fun scheduleGrace(remainingMs: Long) {
        val timerGeneration = generation
        cancelGraceTimer = scheduler.schedule(remainingMs) {
            synchronized(lock) { cancelGraceTimer = null }
            if (timerGeneration == generation) evaluate()
        }
    }

    private fun cancelGrace() {
        cancelGraceTimer?.invoke()
        cancelGraceTimer = null
    }

    private fun endLocked(reason: SessionEndReason): EndEffects {
        val effects = EndEffects(transport, observer, reason)
        generation += 1
        transport = null
        idleSince = null
        cancelGrace()
        state = SessionState.Ended(reason)
        return effects
    }

    private fun isLive(current: SessionState): Boolean = current.liveEndpoint != null

    /** Side effects of closing, run outside [lock] so callbacks cannot deadlock it. */
    private class EndEffects(
        private val transport: SessionTransport?,
        private val observer: SessionObserver?,
        private val reason: SessionEndReason
    ) {
        fun run() {
            transport?.disconnect()
            observer?.onEnded(reason)
        }
    }

    private inner class LeaseHandle(override val kind: SessionLeaseKind) : SessionLease {
        private var released = false

        override fun release() {
            synchronized(lock) {
                if (released) return
                released = true
                leases.remove(this)
            }
            evaluate()
        }
    }
}
