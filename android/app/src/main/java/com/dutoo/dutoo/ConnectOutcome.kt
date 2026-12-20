package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.AuthFrames

/**
 * Pure classification of a connect or session-end observation (FR-020-15, §4.5).
 */
object ConnectOutcome {
    enum class Class {
        Connected,
        Retry,
        ReconnectNow,
        NeedsPairing,
        HostIdentityMismatch,
        Held
    }

    enum class HoldReason {
        UserDisconnected,
        HostEndedSession,
        HostIdentityMismatch,
        TooManyReceivers,
        UnsupportedVersion,
        Unreachable,
        PairingDenied
    }

    sealed class Observation {
        data object TcpTimeout : Observation()
        data object TcpRefused : Observation()
        data object NoRoute : Observation()
        data object ChallengeTimeout : Observation()
        data object OfferForPinnedHost : Observation()
        data object ChallengeSignatureInvalid : Observation()
        data object ConnectedOk : Observation()
        data class Herr(val code: Int) : Observation()
        data class SessionEnd(val reason: Int) : Observation()
        data object EofWhileStreaming : Observation()
        data object LivenessTimeout : Observation()
        data object NetworkLostWhileStreaming : Observation()
        data object UserDisconnect : Observation()
        data object AuthFailedOnce : Observation()
        data object AuthFailedCap : Observation()
    }

    data class Result(
        val classification: Class,
        val holdReason: HoldReason? = null,
        val backoffFloorMs: Long = 0L,
        val message: String? = null
    )

    fun classify(observation: Observation): Result = when (observation) {
        Observation.ConnectedOk -> Result(Class.Connected)
        Observation.TcpTimeout,
        Observation.TcpRefused,
        Observation.NoRoute -> Result(Class.Retry)
        Observation.ChallengeTimeout,
        Observation.OfferForPinnedHost -> Result(Class.NeedsPairing)
        Observation.ChallengeSignatureInvalid -> Result(
            Class.HostIdentityMismatch,
            holdReason = HoldReason.HostIdentityMismatch,
            message = "This is not the host you paired with"
        )
        Observation.EofWhileStreaming,
        Observation.LivenessTimeout,
        Observation.NetworkLostWhileStreaming -> Result(Class.ReconnectNow)
        Observation.UserDisconnect -> Result(
            Class.Held,
            holdReason = HoldReason.UserDisconnected
        )
        Observation.AuthFailedOnce -> Result(Class.Retry)
        Observation.AuthFailedCap -> Result(
            Class.Held,
            holdReason = HoldReason.Unreachable
        )
        is Observation.Herr -> classifyHerr(observation.code)
        is Observation.SessionEnd -> classifySessionEnd(observation.reason)
    }

    private fun classifyHerr(code: Int): Result = when (code) {
        AuthFrames.Herr.PAIRING_DENIED -> Result(
            Class.NeedsPairing,
            holdReason = HoldReason.PairingDenied
        )
        AuthFrames.Herr.RATE_LIMITED,
        AuthFrames.Herr.BUSY -> Result(
            Class.Retry,
            backoffFloorMs = 60_000L
        )
        AuthFrames.Herr.AUTH_FAILED -> Result(Class.Retry)
        AuthFrames.Herr.TOO_MANY_RECEIVERS -> Result(
            Class.Held,
            holdReason = HoldReason.TooManyReceivers,
            message = "Too many devices are connected"
        )
        AuthFrames.Herr.UNSUPPORTED_VERSION -> Result(
            Class.Held,
            holdReason = HoldReason.UnsupportedVersion,
            message = "Update the app"
        )
        else -> Result(Class.Retry)
    }

    private fun classifySessionEnd(reason: Int): Result = when (reason) {
        2 -> Result(Class.NeedsPairing)
        1, 3 -> Result(
            Class.Held,
            holdReason = HoldReason.HostEndedSession
        )
        else -> Result(
            Class.Held,
            holdReason = HoldReason.HostEndedSession
        )
    }
}
