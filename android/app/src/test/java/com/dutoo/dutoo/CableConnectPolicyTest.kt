package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CableConnectPolicyTest {
    @Test
    fun fromButtonDecisionMapsReadyAndDebuggingOff() {
        assertEquals(
            CableConnectState.HIDDEN,
            CableConnectPolicy.fromButtonDecision(
                CableButtonDecision(buttonVisible = false, assumeAdbEnabled = false)
            )
        )
        assertEquals(
            CableConnectState.DEBUGGING_OFF,
            CableConnectPolicy.fromButtonDecision(
                CableButtonDecision(buttonVisible = true, assumeAdbEnabled = false)
            )
        )
        assertEquals(
            CableConnectState.READY,
            CableConnectPolicy.fromButtonDecision(
                CableButtonDecision(buttonVisible = true, assumeAdbEnabled = true)
            )
        )
    }

    @Test
    fun cableTapDebuggingOffShortCircuits() {
        val decision = CableConnectPolicy.onCableTapped(
            CableButtonDecision(buttonVisible = true, assumeAdbEnabled = false),
            tunnelOpen = null
        )
        assertEquals(CableConnectState.DEBUGGING_OFF, decision.state)
        assertEquals("cable_debugging", decision.statusMessageKey)
        assertEquals(
            CableProblem.DEBUGGING_OFF,
            CableConnectPolicy.problemForState(decision.state)
        )
    }

    @Test
    fun cableTapProbesThenReportsTunnelClosedOrConnecting() {
        val button = CableButtonDecision(buttonVisible = true, assumeAdbEnabled = true)
        assertEquals(
            CableConnectState.PROBING,
            CableConnectPolicy.onCableTapped(button, tunnelOpen = null).state
        )
        val closed = CableConnectPolicy.onCableTapped(button, tunnelOpen = false)
        assertEquals(CableConnectState.TUNNEL_CLOSED, closed.state)
        assertEquals("cable_tunnel", closed.statusMessageKey)
        assertEquals(
            CableProblem.TUNNEL_CLOSED,
            CableConnectPolicy.problemForState(closed.state)
        )
        val open = CableConnectPolicy.onCableTapped(button, tunnelOpen = true)
        assertEquals(CableConnectState.CONNECTING, open.state)
        assertNull(open.statusMessageKey)
    }

    @Test
    fun probeTimeoutDefault() {
        assertTrue(CableConnectPolicy.PROBE_TIMEOUT_MS == 400L)
    }

    @Test
    fun hiddenButtonTapIsNoOp() {
        val decision = CableConnectPolicy.onCableTapped(
            CableButtonDecision(buttonVisible = false, assumeAdbEnabled = true),
            tunnelOpen = true
        )
        assertEquals(CableConnectState.HIDDEN, decision.state)
        assertTrue(!decision.buttonVisible)
        assertNull(decision.statusMessageKey)
        assertNull(CableConnectPolicy.problemForState(CableConnectState.READY))
        assertNull(CableConnectPolicy.problemForState(CableConnectState.CONNECTING))
        assertNull(CableConnectPolicy.problemForState(CableConnectState.PROBING))
        assertNull(CableConnectPolicy.problemForState(CableConnectState.HIDDEN))
    }
}
