package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.DiscoveredHost
import com.dutoo.dutoo.protocol.PairingCrypto
import com.dutoo.dutoo.protocol.SavedHost
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-K1 — table-driven foreground / backoff / hold / episode / opt-out. */
class AutoConnectMachineTest {
    private val pub = PairingCrypto.generateEphemeral().second
    private val hostId = ByteArray(16) { 7 }
    private val fp = PairingCrypto.hostFingerprint(pub).joinToString("") {
        "%02x".format(it)
    }

    private fun settings(
        global: Boolean = true,
        paired: Boolean = true
    ): InMemoryAutoConnectSettings {
        val store = InMemoryAutoConnectSettings()
        store.setGlobalEnabled(global)
        if (paired) store.markPaired(hostId.joinToString("") { "%02x".format(it) })
        return store
    }

    private fun machine(
        store: AutoConnectSettingsStore = settings(),
        now: Long = 1_000L
    ): AutoConnectMachine {
        var t = now
        return AutoConnectMachine(
            settings = store,
            clock = { t },
            random01 = { 0.5 }
        ).also {
            // allow tests to advance via Event; clock is fixed unless we mutate t —
            // for HoldEpisode host-absent we pass explicit now through HostSeen path.
            it.onProcessStart()
        }
    }

    private fun pinned() = listOf(
        SavedHost(hostId, pub, "Studio", lastConnectedAt = 10L)
    )

    private fun discovered() = listOf(
        DiscoveredHost("Studio", "10.0.0.9", 7100, fp)
    )

    @Test
    fun foregroundAndHostSeenStartsConnecting() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        val out = m.handle(
            AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered())
        )
        assertEquals(AutoConnectMachine.State.Connecting, out.state)
        assertNotNull(out.tryConnect)
        assertEquals("10.0.0.9:7100", out.tryConnect!!.endpoint)
        assertTrue(out.status!!.contains("Connecting"))
    }

    @Test
    fun connectFailureSchedulesBackoff() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val out = m.handle(
            AutoConnectMachine.Event.ConnectFinished(
                hostIdHex = hostId.joinToString("") { "%02x".format(it) },
                observation = ConnectOutcome.Observation.TcpTimeout
            )
        )
        assertEquals(AutoConnectMachine.State.Backoff, out.state)
        assertEquals(1_000L, out.scheduleTimerMs)
    }

    @Test
    fun eightFailuresHoldUnreachable() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        var last = AutoConnectMachine.Output(AutoConnectMachine.State.Connecting)
        repeat(8) {
            last = m.handle(
                AutoConnectMachine.Event.ConnectFinished(
                    hostIdHex = hex,
                    observation = ConnectOutcome.Observation.TcpRefused
                )
            )
            if (last.state == AutoConnectMachine.State.Backoff) {
                m.handle(AutoConnectMachine.Event.TimerFired)
                m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
            }
        }
        assertEquals(AutoConnectMachine.State.Held, last.state)
        assertEquals(AutoConnectCopy.PAUSED, last.status)
    }

    @Test
    fun userDisconnectHolds() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(AutoConnectMachine.Event.UserDisconnect(hex))
        assertEquals(AutoConnectMachine.State.Held, out.state)
        assertEquals(AutoConnectCopy.PAUSED, out.status)
    }

    @Test
    fun sessionEndRevokedNeedsPairing() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(
            AutoConnectMachine.Event.SessionEnded(
                hostIdHex = hex,
                observation = ConnectOutcome.Observation.SessionEnd(2),
                wasStreaming = true
            )
        )
        assertEquals(AutoConnectMachine.State.NeedsPairing, out.state)
        assertTrue(out.status!!.contains("paired again"))
    }

    @Test
    fun sessionEndHostHolds() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(
            AutoConnectMachine.Event.SessionEnded(
                hostIdHex = hex,
                observation = ConnectOutcome.Observation.SessionEnd(1),
                wasStreaming = true
            )
        )
        assertEquals(AutoConnectMachine.State.Held, out.state)
    }

    @Test
    fun eofWhileStreamingReconnectsImmediately() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        m.handle(
            AutoConnectMachine.Event.ConnectFinished(
                hex,
                ConnectOutcome.Observation.ConnectedOk
            )
        )
        val out = m.handle(
            AutoConnectMachine.Event.SessionEnded(
                hostIdHex = hex,
                observation = ConnectOutcome.Observation.EofWhileStreaming,
                wasStreaming = true
            )
        )
        assertEquals(AutoConnectMachine.State.Connecting, out.state)
        assertEquals(0, out.tryConnect!!.attempt)
        assertEquals(AutoConnectCopy.RECONNECTING, out.status)
    }

    @Test
    fun backgroundStopsBrowse() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        val out = m.handle(AutoConnectMachine.Event.AppBackground)
        assertEquals(AutoConnectMachine.State.Idle, out.state)
        assertTrue(out.stopBrowse)
        assertTrue(out.cancelTimer)
    }

    @Test
    fun globalOptOutDisables() {
        val store = settings(global = false)
        val m = machine(store)
        val out = m.handle(AutoConnectMachine.Event.AppForeground)
        assertEquals(AutoConnectMachine.State.Disabled, out.state)
    }

    @Test
    fun manualConnectClearsHold() {
        val m = machine()
        val hex = hostId.joinToString("") { "%02x".format(it) }
        m.handle(AutoConnectMachine.Event.UserDisconnect(hex))
        val out = m.handle(AutoConnectMachine.Event.UserConnect(hex))
        assertEquals(AutoConnectMachine.State.Idle, out.state)
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        val again = m.handle(
            AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered())
        )
        assertEquals(AutoConnectMachine.State.Connecting, again.state)
    }

    @Test
    fun networkChangeResetsBackoff() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        m.handle(
            AutoConnectMachine.Event.ConnectFinished(
                hex,
                ConnectOutcome.Observation.TcpTimeout
            )
        )
        val out = m.handle(AutoConnectMachine.Event.NetworkAvailable("net-2"))
        assertEquals(AutoConnectMachine.State.Browsing, out.state)
        assertTrue(out.cancelTimer)
    }

    @Test
    fun connectedOpensDisplay() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(
            AutoConnectMachine.Event.ConnectFinished(
                hex,
                ConnectOutcome.Observation.ConnectedOk
            )
        )
        assertEquals(AutoConnectMachine.State.Connected, out.state)
        assertTrue(out.openDisplay)
        assertNull(out.tryConnect)
    }

    @Test
    fun userCancelReturnsToBrowsing() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val out = m.handle(AutoConnectMachine.Event.UserCancel)
        assertEquals(AutoConnectMachine.State.Browsing, out.state)
        assertTrue(out.cancelConnect)
        assertTrue(out.startBrowse)
    }

    @Test
    fun settingsChangedDisablesWhenGlobalOff() {
        val store = settings(global = true)
        val m = machine(store)
        m.handle(AutoConnectMachine.Event.AppForeground)
        store.setGlobalEnabled(false)
        val out = m.handle(AutoConnectMachine.Event.SettingsChanged)
        assertEquals(AutoConnectMachine.State.Disabled, out.state)
        assertTrue(out.stopBrowse)
    }

    @Test
    fun identityMismatchHolds() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(
            AutoConnectMachine.Event.ConnectFinished(
                hex,
                ConnectOutcome.Observation.ChallengeSignatureInvalid
            )
        )
        assertEquals(AutoConnectMachine.State.Held, out.state)
        assertEquals(AutoConnectCopy.IDENTITY_MISMATCH, out.status)
    }

    @Test
    fun rateLimitedUsesSixtySecondFloor() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(
            AutoConnectMachine.Event.ConnectFinished(
                hex,
                ConnectOutcome.Observation.Herr(
                    com.dutoo.dutoo.protocol.AuthFrames.Herr.RATE_LIMITED
                )
            )
        )
        assertEquals(AutoConnectMachine.State.Backoff, out.state)
        assertEquals(60_000L, out.scheduleTimerMs)
    }

    @Test
    fun hostLostWhileConnectingSchedulesBackoff() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(AutoConnectMachine.Event.HostLost(hex))
        assertEquals(AutoConnectMachine.State.Backoff, out.state)
    }

    @Test
    fun needsPairingObservationPersists() {
        val store = settings()
        val m = machine(store)
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val hex = hostId.joinToString("") { "%02x".format(it) }
        val out = m.handle(
            AutoConnectMachine.Event.ConnectFinished(
                hex,
                ConnectOutcome.Observation.OfferForPinnedHost
            )
        )
        assertEquals(AutoConnectMachine.State.NeedsPairing, out.state)
        assertTrue(store.needsPairing(hex))
    }

    @Test
    fun networkLostWhileConnectingReturnsToBrowsing() {
        val m = machine()
        m.handle(AutoConnectMachine.Event.AppForeground)
        m.handle(AutoConnectMachine.Event.NetworkAvailable("net-1"))
        m.handle(AutoConnectMachine.Event.HostsDiscovered(pinned(), discovered()))
        val out = m.handle(AutoConnectMachine.Event.NetworkLost)
        assertEquals(AutoConnectMachine.State.Browsing, out.state)
        assertTrue(out.cancelConnect)
    }
}
