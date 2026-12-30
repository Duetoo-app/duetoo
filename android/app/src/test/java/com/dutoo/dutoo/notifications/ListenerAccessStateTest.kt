package com.dutoo.dutoo.notifications

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** T-23-11 */
class ListenerAccessStateTest {
    @Test
    fun turnOnOff_andGrantPath() {
        assertEquals(ListenerAccessState.NeedsAccess, ListenerAccessMachine.turnOn(false))
        assertTrue(ListenerAccessMachine.turnOn(true) is ListenerAccessState.AccessGranted)
        assertEquals(ListenerAccessState.FeatureOff, ListenerAccessMachine.turnOff())
    }

    @Test
    fun connectDisconnect_andRebindBound() {
        var state: ListenerAccessState = ListenerAccessMachine.turnOn(true)
        state = ListenerAccessMachine.onListenerConnected(state, featureEnabled = true)
        assertEquals(ListenerAccessState.Active, state)

        var decision = ListenerAccessMachine.onListenerDisconnected(
            state,
            featureEnabled = true,
            accessGranted = true
        )
        assertTrue(decision.shouldRequestRebind)
        assertTrue(decision.state is ListenerAccessState.Disconnected)
        state = decision.state

        repeat(ListenerAccessMachine.MAX_REBIND_ATTEMPTS) {
            decision = ListenerAccessMachine.onListenerDisconnected(
                state,
                featureEnabled = true,
                accessGranted = true
            )
            state = decision.state
        }
        val stuck = state as ListenerAccessState.Disconnected
        assertTrue(stuck.stuck)
        assertFalse(decision.shouldRequestRebind)
    }

    @Test
    fun revoke_andFeatureOffWhileGranted() {
        var state: ListenerAccessState = ListenerAccessState.Active
        state = ListenerAccessMachine.onAccessChanged(
            state,
            accessGranted = false,
            featureEnabled = true
        )
        assertEquals(ListenerAccessState.NeedsAccess, state)

        state = ListenerAccessState.Active
        state = ListenerAccessMachine.onAccessChanged(
            state,
            accessGranted = true,
            featureEnabled = false
        )
        assertEquals(ListenerAccessState.FeatureOff, state)
    }

    @Test
    fun restrictedSettingsHelp() {
        assertTrue(ListenerAccessMachine.showRestrictedSettingsHelp(false, true))
        assertFalse(ListenerAccessMachine.showRestrictedSettingsHelp(true, true))
        assertFalse(ListenerAccessMachine.showRestrictedSettingsHelp(false, false))
    }

    @Test
    fun backoffBounded() {
        assertEquals(1_000L, ListenerAccessMachine.backoffMs(1))
        assertEquals(2_000L, ListenerAccessMachine.backoffMs(2))
        assertEquals(ListenerAccessMachine.MAX_BACKOFF_MS, ListenerAccessMachine.backoffMs(20))
    }
}
