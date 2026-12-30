package com.dutoo.dutoo.cast

import com.dutoo.dutoo.protocol.CastAccept
import com.dutoo.dutoo.protocol.ReverseCastReason

/**
 * Phone-side reverse-cast state machine (Spec 024 §3.4 / FR-024-13).
 *
 * Pure: events in, effects out. Adapters own MediaProjection / MediaCodec.
 */
class ReverseCastController {
    enum class State {
        Idle,
        Requesting,
        AwaitingOsConsent,
        Starting,
        Live,
        Paused,
        Hidden,
        ScreenOff,
        Reconfiguring,
        Stopping
    }

    sealed class Event {
        data class UserTapsShare(
            val capabilityNegotiated: Boolean,
            val apiOk: Boolean
        ) : Event()

        data class CastAcceptReceived(val accept: CastAccept) : Event()
        data class CastDeclineReceived(val reason: Int) : Event()
        object AcceptTimeout : Event()
        object SessionClosed : Event()

        object OsConsentGranted : Event()
        object OsConsentDenied : Event()

        object EncoderReady : Event()
        object EncoderLadderExhausted : Event()

        object UserPause : Event()
        object UserResume : Event()
        object ContentHidden : Event()
        object ContentVisible : Event()
        object ScreenOff : Event()
        object ScreenOn : Event()

        object RotationOrSizeChange : Event()
        object ReconfigureComplete : Event()

        object UserStop : Event()
        object ProjectionRevoked : Event()
        object ThermalCritical : Event()
        object Stalled : Event()
        data class RemoteStop(val reason: Int) : Event()

        object ReleaseStepDone : Event()
    }

    sealed class Effect {
        object SendCastRequest : Effect()
        object StartAcceptTimer : Effect()
        object CancelAcceptTimer : Effect()
        object LaunchOsConsent : Effect()
        data class ToastReason(val reason: Int) : Effect()

        object StartForegroundService : Effect()
        object SendCastConfig : Effect()
        object RequestIdr : Effect()
        object MoveTaskToBack : Effect()

        object SendStateLive : Effect()
        object SendStatePaused : Effect()
        object SendStateHidden : Effect()
        object SendStateScreenOff : Effect()

        object StopFeedingFrames : Effect()
        data class SendCastStop(val reason: Int) : Effect()
        object ReleaseEncoder : Effect()
        object ReleaseVirtualDisplay : Effect()
        object StopProjection : Effect()
        object StopService : Effect()
        object CancelNotification : Effect()
    }

    data class Step(
        val state: State,
        val effects: List<Effect>
    )

    var state: State = State.Idle
        private set
    var lastAccept: CastAccept? = null
        private set
    var stopReason: Int? = null
        private set

    private var releaseIndex: Int = -1
    private var releaseReason: Int = ReverseCastReason.USER_STOPPED
    private val releaseEffects: List<Effect> = listOf(
        Effect.StopFeedingFrames,
        Effect.SendCastStop(0), // placeholder; rewritten per stop
        Effect.ReleaseEncoder,
        Effect.ReleaseVirtualDisplay,
        Effect.StopProjection,
        Effect.StopService,
        Effect.CancelNotification
    )

    fun onEvent(event: Event): Step {
        return when (state) {
            State.Idle -> fromIdle(event)
            State.Requesting -> fromRequesting(event)
            State.AwaitingOsConsent -> fromAwaitingConsent(event)
            State.Starting -> fromStarting(event)
            State.Live,
            State.Paused,
            State.Hidden,
            State.ScreenOff -> fromLiveFamily(event)
            State.Reconfiguring -> fromReconfiguring(event)
            State.Stopping -> fromStopping(event)
        }
    }

    private fun fromIdle(event: Event): Step {
        return when (event) {
            is Event.UserTapsShare -> {
                if (!event.capabilityNegotiated || !event.apiOk) {
                    return stay()
                }
                go(
                    State.Requesting,
                    Effect.SendCastRequest,
                    Effect.StartAcceptTimer
                )
            }
            else -> stay()
        }
    }

    private fun fromRequesting(event: Event): Step {
        return when (event) {
            is Event.CastAcceptReceived -> {
                lastAccept = event.accept
                go(
                    State.AwaitingOsConsent,
                    Effect.CancelAcceptTimer,
                    Effect.LaunchOsConsent
                )
            }
            is Event.CastDeclineReceived -> {
                go(
                    State.Idle,
                    Effect.CancelAcceptTimer,
                    Effect.ToastReason(event.reason)
                )
            }
            Event.AcceptTimeout -> {
                go(
                    State.Idle,
                    Effect.CancelAcceptTimer,
                    Effect.ToastReason(ReverseCastReason.ACCEPT_TIMEOUT)
                )
            }
            Event.SessionClosed -> {
                go(
                    State.Idle,
                    Effect.CancelAcceptTimer,
                    Effect.ToastReason(ReverseCastReason.SESSION_ENDED)
                )
            }
            Event.UserStop -> {
                go(
                    State.Idle,
                    Effect.CancelAcceptTimer
                )
            }
            else -> stay()
        }
    }

    private fun fromAwaitingConsent(event: Event): Step {
        return when (event) {
            Event.OsConsentGranted -> {
                go(State.Starting, Effect.StartForegroundService)
            }
            Event.OsConsentDenied -> beginStopping(
                ReverseCastReason.OS_CONSENT_DENIED
            )
            Event.SessionClosed -> beginStopping(
                ReverseCastReason.SESSION_ENDED
            )
            Event.UserStop -> beginStopping(
                ReverseCastReason.USER_STOPPED
            )
            is Event.RemoteStop -> beginStopping(event.reason)
            Event.ProjectionRevoked -> beginStopping(
                ReverseCastReason.PROJECTION_REVOKED
            )
            else -> stay()
        }
    }

    private fun fromStarting(event: Event): Step {
        return when (event) {
            Event.EncoderReady -> {
                go(
                    State.Live,
                    Effect.SendCastConfig,
                    Effect.RequestIdr,
                    Effect.MoveTaskToBack
                )
            }
            Event.EncoderLadderExhausted -> beginStopping(
                ReverseCastReason.ENCODER_FAILED
            )
            Event.RotationOrSizeChange -> stay()
            Event.UserStop -> beginStopping(
                ReverseCastReason.USER_STOPPED
            )
            Event.ProjectionRevoked -> beginStopping(
                ReverseCastReason.PROJECTION_REVOKED
            )
            Event.SessionClosed -> beginStopping(
                ReverseCastReason.SESSION_ENDED
            )
            Event.ThermalCritical -> beginStopping(
                ReverseCastReason.THERMAL_SHUTDOWN
            )
            is Event.RemoteStop -> beginStopping(event.reason)
            else -> stay()
        }
    }

    private fun fromLiveFamily(event: Event): Step {
        return when (event) {
            Event.UserPause -> {
                if (state == State.Paused) return stay()
                go(State.Paused, Effect.SendStatePaused)
            }
            Event.UserResume -> {
                if (state != State.Paused) return stay()
                go(
                    State.Live,
                    Effect.SendStateLive,
                    Effect.RequestIdr
                )
            }
            Event.ContentHidden -> {
                go(State.Hidden, Effect.SendStateHidden)
            }
            Event.ContentVisible -> {
                go(
                    State.Live,
                    Effect.SendStateLive,
                    Effect.RequestIdr
                )
            }
            Event.ScreenOff -> {
                go(State.ScreenOff, Effect.SendStateScreenOff)
            }
            Event.ScreenOn -> {
                go(
                    State.Live,
                    Effect.SendStateLive,
                    Effect.RequestIdr
                )
            }
            Event.RotationOrSizeChange -> {
                go(State.Reconfiguring, Effect.StopFeedingFrames)
            }
            Event.UserStop -> beginStopping(
                ReverseCastReason.USER_STOPPED
            )
            Event.ProjectionRevoked -> beginStopping(
                ReverseCastReason.PROJECTION_REVOKED
            )
            Event.ThermalCritical -> beginStopping(
                ReverseCastReason.THERMAL_SHUTDOWN
            )
            Event.Stalled -> beginStopping(
                ReverseCastReason.STALLED
            )
            Event.SessionClosed -> beginStopping(
                ReverseCastReason.SESSION_ENDED
            )
            is Event.RemoteStop -> beginStopping(event.reason)
            else -> stay()
        }
    }

    private fun fromReconfiguring(event: Event): Step {
        return when (event) {
            Event.ReconfigureComplete -> {
                go(
                    State.Live,
                    Effect.SendCastConfig,
                    Effect.RequestIdr
                )
            }
            Event.UserStop -> beginStopping(
                ReverseCastReason.USER_STOPPED
            )
            Event.ProjectionRevoked -> beginStopping(
                ReverseCastReason.PROJECTION_REVOKED
            )
            Event.SessionClosed -> beginStopping(
                ReverseCastReason.SESSION_ENDED
            )
            Event.ThermalCritical -> beginStopping(
                ReverseCastReason.THERMAL_SHUTDOWN
            )
            Event.Stalled -> beginStopping(
                ReverseCastReason.STALLED
            )
            is Event.RemoteStop -> beginStopping(event.reason)
            else -> stay()
        }
    }

    private fun fromStopping(event: Event): Step {
        // Idempotent: extra stop/revoke/session events are ignored while
        // ordered release continues; ReleaseStepDone advances once each.
        return when (event) {
            Event.ReleaseStepDone -> advanceRelease()
            Event.UserStop,
            Event.ProjectionRevoked,
            Event.SessionClosed,
            Event.ThermalCritical,
            Event.Stalled,
            is Event.RemoteStop,
            Event.OsConsentDenied -> stay()
            else -> stay()
        }
    }

    private fun beginStopping(reason: Int): Step {
        if (state == State.Stopping) return stay()
        stopReason = reason
        releaseReason = reason
        releaseIndex = 0
        state = State.Stopping
        return Step(state, listOf(effectAt(0)))
    }

    private fun advanceRelease(): Step {
        if (releaseIndex < 0) {
            state = State.Idle
            return Step(state, emptyList())
        }
        releaseIndex += 1
        if (releaseIndex >= releaseEffects.size) {
            releaseIndex = -1
            state = State.Idle
            lastAccept = null
            return Step(state, emptyList())
        }
        return Step(state, listOf(effectAt(releaseIndex)))
    }

    private fun effectAt(index: Int): Effect {
        val raw = releaseEffects[index]
        return if (raw is Effect.SendCastStop) {
            Effect.SendCastStop(releaseReason)
        } else {
            raw
        }
    }

    private fun go(next: State, vararg effects: Effect): Step {
        state = next
        return Step(state, effects.toList())
    }

    private fun stay(): Step = Step(state, emptyList())

    /** Ordered release effect count (for tests). */
    fun releaseStepCount(): Int = releaseEffects.size

    /** Resets the state machine cleanly to [State.Idle] after teardown or cancellation. */
    fun reset() {
        state = State.Idle
        releaseIndex = -1
        lastAccept = null
        stopReason = null
    }
}
