package com.dutoo.dutoo.protocol

/**
 * Pure state router for Spec 026 Shared Keyboard & Mouse on Android.
 *
 * Hard-gates injection on:
 * - `userEnabled` (per-trusted-host consent, defaults to `false`)
 * - `!extendedDisplayActive` (D4=A: mutual exclusion with Extended Display)
 * - `!screenLocked` (auto-leaves when the device locks)
 * - `accessibilityConnected` (Standard Mode)
 */
class SharedKmRouter {
    var currentState: SharedKmState = SharedKmState(
        mode = SharedKmMode.OFF,
        reason = SharedKmStateReason.USER
    )
        private set

    var focusedOnDevice: Boolean = false
        private set

    fun update(
        userEnabled: Boolean,
        extendedDisplayActive: Boolean,
        screenLocked: Boolean,
        accessibilityConnected: Boolean
    ): SharedKmState {
        val next = when {
            extendedDisplayActive -> SharedKmState(
                mode = SharedKmMode.OFF,
                reason = SharedKmStateReason.DISPLAY_ACTIVE
            )
            screenLocked -> SharedKmState(
                mode = SharedKmMode.OFF,
                reason = SharedKmStateReason.SCREEN_LOCKED
            )
            !userEnabled -> SharedKmState(
                mode = SharedKmMode.OFF,
                reason = SharedKmStateReason.USER
            )
            !accessibilityConnected -> SharedKmState(
                mode = SharedKmMode.NEEDS_PERMISSION,
                reason = SharedKmStateReason.USER
            )
            else -> SharedKmState(
                mode = SharedKmMode.READY_STANDARD,
                reason = SharedKmStateReason.USER
            )
        }
        currentState = next
        if (!next.mode.isReady) {
            focusedOnDevice = false
        }
        return next
    }

    fun onEnter(): Boolean {
        if (!currentState.mode.isReady) return false
        focusedOnDevice = true
        return true
    }

    fun onLeave() {
        focusedOnDevice = false
    }
}
