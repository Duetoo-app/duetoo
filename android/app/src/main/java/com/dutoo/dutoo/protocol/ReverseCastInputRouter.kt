package com.dutoo.dutoo.protocol

/**
 * Pure dual-backend router for Spec 025: selects Enhanced (Developer Mode / ADB)
 * when opted in & available, falls back automatically to Standard (Accessibility),
 * and hard-gates everything on [castLive].
 */
class ReverseCastInputRouter {
    var currentState: CastControlState = CastControlState(
        ReverseCastInputMode.OFF,
        ReverseCastInputReason.CAST_INACTIVE
    )
        private set

    fun update(
        castLive: Boolean,
        userEnabled: Boolean,
        accessibilityConnected: Boolean,
        enhancedOptIn: Boolean,
        enhancedAvailable: Boolean
    ): CastControlState {
        val previous = currentState
        val next = when {
            !castLive -> CastControlState(
                ReverseCastInputMode.OFF,
                ReverseCastInputReason.CAST_INACTIVE
            )
            !userEnabled -> CastControlState(
                ReverseCastInputMode.OFF,
                ReverseCastInputReason.USER
            )
            enhancedOptIn && enhancedAvailable -> CastControlState(
                ReverseCastInputMode.ENHANCED,
                ReverseCastInputReason.USER
            )
            accessibilityConnected -> {
                val reason = if (previous.mode == ReverseCastInputMode.ENHANCED) {
                    ReverseCastInputReason.FALLBACK
                } else {
                    ReverseCastInputReason.USER
                }
                CastControlState(ReverseCastInputMode.STANDARD, reason)
            }
            else -> CastControlState(
                ReverseCastInputMode.NEEDS_PERMISSION,
                ReverseCastInputReason.USER
            )
        }
        currentState = next
        return next
    }
}
