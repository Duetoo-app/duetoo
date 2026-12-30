package com.dutoo.dutoo.cast

import com.dutoo.dutoo.protocol.CastAccept
import com.dutoo.dutoo.protocol.ReverseCastCodec
import com.dutoo.dutoo.protocol.ReverseCastReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-24-08 — phone controller state machine. */
class ReverseCastControllerTest {

    private fun accept() = CastAccept(
        codec = ReverseCastCodec.AVC,
        maxPixels = 2_073_600L,
        fps = 30,
        targetBps = 6_000_000L,
        idrIntervalMs = 2000,
        flags = 0
    )

    private fun ReverseCastController.driveToLive(): List<ReverseCastController.Effect> {
        val effects = mutableListOf<ReverseCastController.Effect>()
        effects += onEvent(
            ReverseCastController.Event.UserTapsShare(
                capabilityNegotiated = true,
                apiOk = true
            )
        ).effects
        effects += onEvent(
            ReverseCastController.Event.CastAcceptReceived(accept())
        ).effects
        effects += onEvent(
            ReverseCastController.Event.OsConsentGranted
        ).effects
        effects += onEvent(
            ReverseCastController.Event.EncoderReady
        ).effects
        return effects
    }

    private fun ReverseCastController.finishStopping(
        reason: Int
    ): List<ReverseCastController.Effect> {
        val effects = mutableListOf<ReverseCastController.Effect>()
        // beginStopping already emitted the first release effect
        repeat(releaseStepCount() - 1) {
            effects += onEvent(
                ReverseCastController.Event.ReleaseStepDone
            ).effects
        }
        val last = onEvent(ReverseCastController.Event.ReleaseStepDone)
        effects += last.effects
        assertEquals(ReverseCastController.State.Idle, state)
        assertEquals(reason, stopReason)
        return effects
    }

    @Test
    fun happyPathToLive() {
        val c = ReverseCastController()
        val effects = c.driveToLive()
        assertEquals(ReverseCastController.State.Live, c.state)
        assertTrue(
            effects.contains(ReverseCastController.Effect.SendCastRequest)
        )
        assertTrue(
            effects.contains(ReverseCastController.Effect.LaunchOsConsent)
        )
        assertTrue(
            effects.contains(ReverseCastController.Effect.StartForegroundService)
        )
        assertTrue(
            effects.contains(ReverseCastController.Effect.SendCastConfig)
        )
        assertTrue(
            effects.contains(ReverseCastController.Effect.RequestIdr)
        )
        assertTrue(
            effects.contains(ReverseCastController.Effect.MoveTaskToBack)
        )
    }

    @Test
    fun startBlockedWhenCapabilityNotNegotiated() {
        val c = ReverseCastController()
        val step = c.onEvent(
            ReverseCastController.Event.UserTapsShare(
                capabilityNegotiated = false,
                apiOk = true
            )
        )
        assertEquals(ReverseCastController.State.Idle, step.state)
        assertTrue(step.effects.isEmpty())
    }

    @Test
    fun startBlockedWhenApiNotOk() {
        val c = ReverseCastController()
        val step = c.onEvent(
            ReverseCastController.Event.UserTapsShare(
                capabilityNegotiated = true,
                apiOk = false
            )
        )
        assertEquals(ReverseCastController.State.Idle, step.state)
    }

    @Test
    fun macDeclineReturnsIdleWithToast() {
        val c = ReverseCastController()
        c.onEvent(
            ReverseCastController.Event.UserTapsShare(true, true)
        )
        val step = c.onEvent(
            ReverseCastController.Event.CastDeclineReceived(
                ReverseCastReason.DECLINED_BY_USER
            )
        )
        assertEquals(ReverseCastController.State.Idle, step.state)
        assertTrue(
            step.effects.contains(
                ReverseCastController.Effect.ToastReason(
                    ReverseCastReason.DECLINED_BY_USER
                )
            )
        )
        assertTrue(
            step.effects.contains(
                ReverseCastController.Effect.CancelAcceptTimer
            )
        )
    }

    @Test
    fun macAcceptTimeout() {
        val c = ReverseCastController()
        c.onEvent(
            ReverseCastController.Event.UserTapsShare(true, true)
        )
        val step = c.onEvent(ReverseCastController.Event.AcceptTimeout)
        assertEquals(ReverseCastController.State.Idle, step.state)
        assertTrue(
            step.effects.contains(
                ReverseCastController.Effect.ToastReason(
                    ReverseCastReason.ACCEPT_TIMEOUT
                )
            )
        )
    }

    @Test
    fun osConsentDeniedStopsWithOrderedRelease() {
        val c = ReverseCastController()
        c.onEvent(ReverseCastController.Event.UserTapsShare(true, true))
        c.onEvent(
            ReverseCastController.Event.CastAcceptReceived(accept())
        )
        val first = c.onEvent(ReverseCastController.Event.OsConsentDenied)
        assertEquals(ReverseCastController.State.Stopping, first.state)
        assertEquals(
            ReverseCastController.Effect.StopFeedingFrames,
            first.effects.single()
        )
        val released = mutableListOf<ReverseCastController.Effect>()
        released += first.effects
        released += c.finishStopping(ReverseCastReason.OS_CONSENT_DENIED)
        assertEquals(
            ReverseCastController.Effect.StopFeedingFrames,
            released[0]
        )
        assertEquals(
            ReverseCastController.Effect.SendCastStop(
                ReverseCastReason.OS_CONSENT_DENIED
            ),
            released[1]
        )
        assertEquals(
            ReverseCastController.Effect.ReleaseEncoder,
            released[2]
        )
        assertEquals(
            ReverseCastController.Effect.ReleaseVirtualDisplay,
            released[3]
        )
        assertEquals(
            ReverseCastController.Effect.StopProjection,
            released[4]
        )
        assertEquals(
            ReverseCastController.Effect.StopService,
            released[5]
        )
        assertEquals(
            ReverseCastController.Effect.CancelNotification,
            released[6]
        )
    }

    @Test
    fun stopPathsFromLiveFamily() {
        data class Case(
            val event: ReverseCastController.Event,
            val reason: Int
        )
        val cases = listOf(
            Case(
                ReverseCastController.Event.UserStop,
                ReverseCastReason.USER_STOPPED
            ),
            Case(
                ReverseCastController.Event.ProjectionRevoked,
                ReverseCastReason.PROJECTION_REVOKED
            ),
            Case(
                ReverseCastController.Event.ThermalCritical,
                ReverseCastReason.THERMAL_SHUTDOWN
            ),
            Case(
                ReverseCastController.Event.Stalled,
                ReverseCastReason.STALLED
            ),
            Case(
                ReverseCastController.Event.SessionClosed,
                ReverseCastReason.SESSION_ENDED
            ),
            Case(
                ReverseCastController.Event.RemoteStop(
                    ReverseCastReason.VIEWER_CLOSED
                ),
                ReverseCastReason.VIEWER_CLOSED
            )
        )
        for (case in cases) {
            val c = ReverseCastController()
            c.driveToLive()
            val first = c.onEvent(case.event)
            assertEquals(
                ReverseCastController.State.Stopping,
                first.state
            )
            c.finishStopping(case.reason)
        }
    }

    @Test
    fun pauseResumeAndHiddenScreenOff() {
        val c = ReverseCastController()
        c.driveToLive()
        assertEquals(
            ReverseCastController.State.Paused,
            c.onEvent(ReverseCastController.Event.UserPause).state
        )
        assertEquals(
            ReverseCastController.State.Live,
            c.onEvent(ReverseCastController.Event.UserResume).state
        )
        assertEquals(
            ReverseCastController.State.Hidden,
            c.onEvent(ReverseCastController.Event.ContentHidden).state
        )
        assertEquals(
            ReverseCastController.State.Live,
            c.onEvent(ReverseCastController.Event.ContentVisible).state
        )
        assertEquals(
            ReverseCastController.State.ScreenOff,
            c.onEvent(ReverseCastController.Event.ScreenOff).state
        )
        assertEquals(
            ReverseCastController.State.Live,
            c.onEvent(ReverseCastController.Event.ScreenOn).state
        )
    }

    @Test
    fun rotationDuringLiveReconfigures() {
        val c = ReverseCastController()
        c.driveToLive()
        assertEquals(
            ReverseCastController.State.Reconfiguring,
            c.onEvent(
                ReverseCastController.Event.RotationOrSizeChange
            ).state
        )
        val done = c.onEvent(
            ReverseCastController.Event.ReconfigureComplete
        )
        assertEquals(ReverseCastController.State.Live, done.state)
        assertTrue(
            done.effects.contains(
                ReverseCastController.Effect.SendCastConfig
            )
        )
        assertTrue(
            done.effects.contains(
                ReverseCastController.Effect.RequestIdr
            )
        )
    }

    @Test
    fun rotationDuringStartIsIgnoredUntilLive() {
        val c = ReverseCastController()
        c.onEvent(ReverseCastController.Event.UserTapsShare(true, true))
        c.onEvent(
            ReverseCastController.Event.CastAcceptReceived(accept())
        )
        c.onEvent(ReverseCastController.Event.OsConsentGranted)
        val step = c.onEvent(
            ReverseCastController.Event.RotationOrSizeChange
        )
        assertEquals(ReverseCastController.State.Starting, step.state)
        assertTrue(step.effects.isEmpty())
    }

    @Test
    fun encoderLadderExhaustedStops() {
        val c = ReverseCastController()
        c.onEvent(ReverseCastController.Event.UserTapsShare(true, true))
        c.onEvent(
            ReverseCastController.Event.CastAcceptReceived(accept())
        )
        c.onEvent(ReverseCastController.Event.OsConsentGranted)
        c.onEvent(ReverseCastController.Event.EncoderLadderExhausted)
        c.finishStopping(ReverseCastReason.ENCODER_FAILED)
    }

    @Test
    fun doubleStopDuringReleaseIsIdempotent() {
        val c = ReverseCastController()
        c.driveToLive()
        c.onEvent(ReverseCastController.Event.UserStop)
        // Extra stops while releasing must not re-emit or jump state.
        val extra = c.onEvent(ReverseCastController.Event.UserStop)
        assertEquals(ReverseCastController.State.Stopping, extra.state)
        assertTrue(extra.effects.isEmpty())
        val revoked = c.onEvent(
            ReverseCastController.Event.ProjectionRevoked
        )
        assertTrue(revoked.effects.isEmpty())
        c.finishStopping(ReverseCastReason.USER_STOPPED)
        // Second full stop from Idle is a no-op.
        val again = c.onEvent(ReverseCastController.Event.UserStop)
        assertEquals(ReverseCastController.State.Idle, again.state)
        assertTrue(again.effects.isEmpty())
    }

    @Test
    fun exactlyOnceOrderedRelease() {
        val c = ReverseCastController()
        c.driveToLive()
        val first = c.onEvent(ReverseCastController.Event.UserStop)
        val all = mutableListOf<ReverseCastController.Effect>()
        all += first.effects
        all += c.finishStopping(ReverseCastReason.USER_STOPPED)
        assertEquals(c.releaseStepCount(), all.size)
        assertEquals(all.toSet().size, all.size)
    }

    @Test
    fun sessionClosedWhileRequestingToastsAndIdles() {
        val c = ReverseCastController()
        c.onEvent(ReverseCastController.Event.UserTapsShare(true, true))
        val step = c.onEvent(ReverseCastController.Event.SessionClosed)
        assertEquals(ReverseCastController.State.Idle, step.state)
        assertTrue(
            step.effects.contains(
                ReverseCastController.Effect.ToastReason(
                    ReverseCastReason.SESSION_ENDED
                )
            )
        )
    }
}
