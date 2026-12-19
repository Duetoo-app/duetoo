package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.DiscoveredHost
import com.dutoo.dutoo.protocol.SavedHost

/**
 * Pure auto-connect controller (FR-020-10 … FR-020-18).
 *
 * Owns browse / connect / backoff / hold decisions. Adapters apply [Output].
 */
@Suppress("ReturnCount", "CyclomaticComplexMethod")
class AutoConnectMachine(
    private val settings: AutoConnectSettingsStore,
    private val clock: () -> Long,
    private val random01: () -> Double = { 0.5 },
    private val episode: HoldEpisode = HoldEpisode(clock)
) {
    enum class State {
        Disabled,
        Idle,
        Browsing,
        Connecting,
        Connected,
        Backoff,
        Held,
        NeedsPairing
    }

    data class ConnectTarget(
        val hostIdHex: String,
        val hostName: String,
        val endpoint: String,
        val attempt: Int
    )

    data class Output(
        val state: State,
        val startBrowse: Boolean = false,
        val stopBrowse: Boolean = false,
        val tryConnect: ConnectTarget? = null,
        val cancelConnect: Boolean = false,
        val scheduleTimerMs: Long? = null,
        val cancelTimer: Boolean = false,
        val openDisplay: Boolean = false,
        val status: String? = null,
        val hostTrust: HostTrustEvent? = null
    )

    sealed class Event {
        data object AppForeground : Event()
        data object AppBackground : Event()
        data class NetworkAvailable(val networkId: String) : Event()
        data object NetworkLost : Event()
        data class HostsDiscovered(
            val pinned: List<SavedHost>,
            val discovered: List<DiscoveredHost>
        ) : Event()
        data class HostLost(val hostIdHex: String) : Event()
        data class ConnectFinished(
            val hostIdHex: String,
            val observation: ConnectOutcome.Observation
        ) : Event()
        data class SessionEnded(
            val hostIdHex: String,
            val observation: ConnectOutcome.Observation,
            val wasStreaming: Boolean
        ) : Event()
        data object TimerFired : Event()
        data class UserConnect(val hostIdHex: String) : Event()
        data class UserDisconnect(val hostIdHex: String) : Event()
        data object UserCancel : Event()
        data object SettingsChanged : Event()
    }

    private var state: State = State.Idle
    private var foreground = false
    private var networkId: String? = null
    private var attempt = 0
    private var activeHost: ConnectTarget? = null
    private var lastPinned: List<SavedHost> = emptyList()
    private var lastDiscovered: List<DiscoveredHost> = emptyList()
    private var recordedNetworkId: String? = null

    fun currentState(): State = state

    fun onProcessStart(): Output {
        episode.onProcessStart()
        return enterIdle(stopBrowse = false)
    }

    fun handle(event: Event): Output = when (event) {
        Event.AppForeground -> onForeground()
        Event.AppBackground -> onBackground()
        is Event.NetworkAvailable -> onNetwork(event.networkId)
        Event.NetworkLost -> onNetworkLost()
        is Event.HostsDiscovered -> onHosts(event.pinned, event.discovered)
        is Event.HostLost -> onHostLost(event.hostIdHex)
        is Event.ConnectFinished -> onConnectFinished(event.hostIdHex, event.observation)
        is Event.SessionEnded -> onSessionEnded(
            event.hostIdHex,
            event.observation,
            event.wasStreaming
        )
        Event.TimerFired -> onTimer()
        is Event.UserConnect -> onUserConnect(event.hostIdHex)
        is Event.UserDisconnect -> onUserDisconnect(event.hostIdHex)
        Event.UserCancel -> onUserCancel()
        Event.SettingsChanged -> onSettingsChanged()
    }

    private fun onForeground(): Output {
        foreground = true
        if (!settings.isGlobalEnabled()) {
            state = State.Disabled
            return Output(state = state, stopBrowse = true, cancelTimer = true)
        }
        return startBrowsing()
    }

    private fun onBackground(): Output {
        foreground = false
        if (state == State.Connected) {
            return Output(state = state, stopBrowse = true, cancelTimer = true)
        }
        activeHost = null
        attempt = 0
        state = State.Idle
        return Output(
            state = state,
            stopBrowse = true,
            cancelConnect = true,
            cancelTimer = true
        )
    }

    private fun onNetwork(id: String): Output {
        episode.onNetworkChanged(id)
        networkId = id
        recordedNetworkId = recordedNetworkId ?: id
        attempt = 0
        if (!foreground || !settings.isGlobalEnabled()) {
            return Output(state = state)
        }
        return startBrowsing(resetBackoff = true)
    }

    private fun onNetworkLost(): Output {
        episode.onNetworkChanged(null)
        networkId = null
        if (state == State.Connected || state == State.Connecting) {
            val host = activeHost
            state = State.Browsing
            return Output(
                state = state,
                cancelConnect = true,
                status = host?.let { AutoConnectCopy.lookingFor(it.hostName) }
            )
        }
        return Output(state = state)
    }

    private fun onHosts(
        pinned: List<SavedHost>,
        discovered: List<DiscoveredHost>
    ): Output {
        lastPinned = pinned
        lastDiscovered = discovered
        if (!foreground || !settings.isGlobalEnabled()) {
            state = if (!settings.isGlobalEnabled()) State.Disabled else state
            return Output(state = state)
        }
        if (state == State.Connected || state == State.Connecting) {
            return Output(state = state)
        }
        if (state == State.Backoff || state == State.Held || state == State.NeedsPairing) {
            // Still refresh candidate visibility for status, but do not auto-start.
            if (state == State.Held || state == State.NeedsPairing) {
                return Output(state = state, status = statusForHeld())
            }
        }
        val candidate = HostCandidatePicker.pick(pinned, discovered)
            ?: HostCandidatePicker.fastPathEndpoint(
                pinned,
                networkId,
                recordedNetworkId
            )
        if (candidate == null) {
            state = State.Browsing
            return Output(
                state = state,
                startBrowse = true,
                status = pinned.firstOrNull()?.let {
                    AutoConnectCopy.notNearby(it.displayName())
                }
            )
        }
        val key = candidate.fingerprintHex
        episode.onHostSeen(key)
        if (episode.isHeld(key) || episode.needsPairing(key) ||
            settings.needsPairing(hexId(candidate.hostId))
        ) {
            state = if (episode.needsPairing(key) ||
                settings.needsPairing(hexId(candidate.hostId))
            ) {
                State.NeedsPairing
            } else {
                State.Held
            }
            return Output(state = state, status = statusForHeld(candidate.hostName))
        }
        if (!AutoConnectSettingsPolicy.shouldAutoConnect(settings, hexId(candidate.hostId))) {
            state = State.Disabled
            return Output(state = state, stopBrowse = true)
        }
        if (episode.oneShotUsed(key)) {
            state = State.NeedsPairing
            return Output(
                state = state,
                status = AutoConnectCopy.needsPairing(candidate.hostName)
            )
        }
        return beginConnect(candidate, attempt = 0)
    }

    private fun onHostLost(hostIdHex: String): Output {
        if (activeHost?.hostIdHex.equals(hostIdHex, ignoreCase = true) &&
            state == State.Connecting
        ) {
            return scheduleBackoff(hostIdHex, floorMs = 0L)
        }
        return Output(state = state)
    }

    private fun onConnectFinished(
        hostIdHex: String,
        observation: ConnectOutcome.Observation
    ): Output {
        val result = ConnectOutcome.classify(observation)
        val name = activeHost?.hostName.orEmpty()
        val key = activeHost?.hostIdHex ?: hostIdHex
        return when (result.classification) {
            ConnectOutcome.Class.Connected -> {
                attempt = 0
                episode.resetFailures(key)
                recordedNetworkId = networkId
                state = State.Connected
                Output(
                    state = state,
                    openDisplay = true,
                    cancelTimer = true,
                    stopBrowse = true
                )
            }
            ConnectOutcome.Class.ReconnectNow -> beginConnect(
                fromActive = true,
                attemptOverride = 0
            )
            ConnectOutcome.Class.NeedsPairing -> {
                episode.markNeedsPairing(key, persist = true)
                settings.setNeedsPairing(hostIdHex, true)
                state = State.NeedsPairing
                val trust = activeHost?.let {
                    // hostId bytes unknown here; coordinator maps hex → event.
                    null
                }
                Output(
                    state = state,
                    cancelTimer = true,
                    status = AutoConnectCopy.needsPairing(name),
                    hostTrust = trust
                )
            }
            ConnectOutcome.Class.HostIdentityMismatch -> {
                episode.hold(key, ConnectOutcome.HoldReason.HostIdentityMismatch)
                state = State.Held
                Output(
                    state = state,
                    cancelTimer = true,
                    status = AutoConnectCopy.IDENTITY_MISMATCH
                )
            }
            ConnectOutcome.Class.Held -> {
                val reason = result.holdReason ?: ConnectOutcome.HoldReason.Unreachable
                episode.hold(key, reason)
                state = State.Held
                Output(
                    state = state,
                    cancelTimer = true,
                    status = result.message ?: AutoConnectCopy.PAUSED
                )
            }
            ConnectOutcome.Class.Retry -> {
                val failures = episode.recordFailure(key)
                if (failures >= ReconnectBackoff.MAX_FAILURES_BEFORE_HOLD) {
                    episode.hold(key, ConnectOutcome.HoldReason.Unreachable)
                    state = State.Held
                    return Output(
                        state = state,
                        cancelTimer = true,
                        status = AutoConnectCopy.PAUSED
                    )
                }
                scheduleBackoff(key, result.backoffFloorMs)
            }
        }
    }

    private fun onSessionEnded(
        hostIdHex: String,
        observation: ConnectOutcome.Observation,
        wasStreaming: Boolean
    ): Output {
        val adjusted = when {
            observation is ConnectOutcome.Observation.SessionEnd -> observation
            wasStreaming && observation is ConnectOutcome.Observation.EofWhileStreaming ->
                observation
            wasStreaming -> ConnectOutcome.Observation.EofWhileStreaming
            else -> observation
        }
        if (adjusted is ConnectOutcome.Observation.UserDisconnect) {
            return onUserDisconnect(hostIdHex)
        }
        if (adjusted is ConnectOutcome.Observation.SessionEnd && adjusted.reason == 2) {
            episode.markNeedsPairing(hostIdHex, persist = true)
            settings.setNeedsPairing(hostIdHex, true)
            state = State.NeedsPairing
            return Output(
                state = state,
                status = AutoConnectCopy.needsPairing(activeHost?.hostName.orEmpty())
            )
        }
        return onConnectFinished(hostIdHex, adjusted)
    }

    private fun onTimer(): Output {
        if (state != State.Backoff) return Output(state = state)
        if (!foreground || !settings.isGlobalEnabled()) {
            state = State.Idle
            return Output(state = state, stopBrowse = true)
        }
        val candidate = HostCandidatePicker.pick(lastPinned, lastDiscovered)
            ?: return startBrowsing()
        return beginConnect(candidate, attempt)
    }

    private fun onUserConnect(hostIdHex: String): Output {
        episode.clearHold(hostIdHex)
        episode.clearNeedsPairing(hostIdHex)
        settings.setNeedsPairing(hostIdHex, false)
        attempt = 0
        // Manual connect is driven by the UI; machine clears holds only.
        state = State.Idle
        return Output(state = state, cancelTimer = true)
    }

    private fun onUserDisconnect(hostIdHex: String): Output {
        episode.hold(hostIdHex, ConnectOutcome.HoldReason.UserDisconnected)
        activeHost = null
        state = State.Held
        return Output(
            state = state,
            cancelConnect = true,
            cancelTimer = true,
            stopBrowse = false,
            status = AutoConnectCopy.PAUSED
        )
    }

    private fun onUserCancel(): Output {
        activeHost = null
        attempt = 0
        state = if (foreground) State.Browsing else State.Idle
        return Output(
            state = state,
            cancelConnect = true,
            cancelTimer = true,
            startBrowse = foreground,
            status = null
        )
    }

    private fun onSettingsChanged(): Output {
        if (!settings.isGlobalEnabled()) {
            state = State.Disabled
            return Output(
                state = state,
                stopBrowse = true,
                cancelConnect = true,
                cancelTimer = true
            )
        }
        if (foreground && state == State.Disabled) {
            return startBrowsing()
        }
        return Output(state = state)
    }

    private fun startBrowsing(resetBackoff: Boolean = false): Output {
        if (resetBackoff) attempt = 0
        state = State.Browsing
        return Output(
            state = state,
            startBrowse = true,
            cancelTimer = resetBackoff
        )
    }

    private fun beginConnect(
        candidate: HostCandidatePicker.Candidate,
        attempt: Int
    ): Output {
        this.attempt = attempt
        val target = ConnectTarget(
            hostIdHex = hexId(candidate.hostId),
            hostName = candidate.hostName,
            endpoint = candidate.endpoint,
            attempt = attempt
        )
        activeHost = target
        state = State.Connecting
        return Output(
            state = state,
            tryConnect = target,
            cancelTimer = true,
            status = if (attempt == 0) {
                AutoConnectCopy.connectingTo(candidate.hostName)
            } else {
                AutoConnectCopy.RECONNECTING
            }
        )
    }

    private fun beginConnect(fromActive: Boolean, attemptOverride: Int): Output {
        val current = activeHost ?: return startBrowsing()
        if (!fromActive) return startBrowsing()
        attempt = attemptOverride
        val target = current.copy(attempt = attemptOverride)
        activeHost = target
        state = State.Connecting
        return Output(
            state = state,
            tryConnect = target,
            cancelTimer = true,
            status = AutoConnectCopy.RECONNECTING
        )
    }

    private fun scheduleBackoff(@Suppress("UNUSED_PARAMETER") hostKey: String, floorMs: Long): Output {
        val delay = ReconnectBackoff.delayMs(attempt, random01(), floorMs)
        attempt += 1
        state = State.Backoff
        return Output(
            state = state,
            scheduleTimerMs = delay,
            status = AutoConnectCopy.RECONNECTING
        )
    }

    private fun enterIdle(stopBrowse: Boolean): Output {
        state = State.Idle
        return Output(state = state, stopBrowse = stopBrowse, cancelTimer = true)
    }

    private fun statusForHeld(name: String? = null): String {
        val hostName = name ?: activeHost?.hostName.orEmpty()
        val key = activeHost?.hostIdHex
        val reason = key?.let { episode.holdReason(it) }
        return when (reason) {
            ConnectOutcome.HoldReason.HostIdentityMismatch ->
                AutoConnectCopy.IDENTITY_MISMATCH
            ConnectOutcome.HoldReason.PairingDenied ->
                AutoConnectCopy.needsPairing(hostName)
            else -> AutoConnectCopy.PAUSED
        }
    }

    private fun hexId(id: ByteArray): String =
        id.joinToString("") { "%02x".format(it) }
}
