package com.dutoo.dutoo

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReceiverExitPolicyTest {

    @Test
    fun finishingClosesSocket() {
        assertTrue(
            ReceiverExitPolicy.shouldCloseSocket(
                isFinishing = true,
                isDestroyed = false,
                isTaskRemoved = false,
                isChangingConfigurations = false
            )
        )
    }

    @Test
    fun destroyedClosesSocket() {
        assertTrue(
            ReceiverExitPolicy.shouldCloseSocket(
                isFinishing = false,
                isDestroyed = true,
                isTaskRemoved = false,
                isChangingConfigurations = false
            )
        )
    }

    @Test
    fun taskRemovedClosesSocket() {
        assertTrue(
            ReceiverExitPolicy.shouldCloseSocket(
                isFinishing = false,
                isDestroyed = false,
                isTaskRemoved = true,
                isChangingConfigurations = false
            )
        )
    }

    @Test
    fun destroyDuringConfigurationChangeStillClosesSocket() {
        // DisplayActivity only declares a subset of configChanges; uiMode /
        // density / locale recreations must not leak the old socket.
        assertTrue(
            ReceiverExitPolicy.shouldCloseSocket(
                isFinishing = false,
                isDestroyed = true,
                isTaskRemoved = false,
                isChangingConfigurations = true
            )
        )
    }

    @Test
    fun idleLifecycleKeepsSocket() {
        assertFalse(
            ReceiverExitPolicy.shouldCloseSocket(
                isFinishing = false,
                isDestroyed = false,
                isTaskRemoved = false,
                isChangingConfigurations = false
            )
        )
    }
}
