package com.dutoo.dutoo.cast

/**
 * Thermal / battery limits for reverse cast (Spec 024 §3.6.8 / FR-024-26).
 *
 * Status values match [android.os.PowerManager] thermal constants.
 */
object CastThermalPolicy {
    const val STATUS_NONE: Int = 0
    const val STATUS_LIGHT: Int = 1
    const val STATUS_MODERATE: Int = 2
    const val STATUS_SEVERE: Int = 3
    const val STATUS_CRITICAL: Int = 4
    const val STATUS_EMERGENCY: Int = 5
    const val STATUS_SHUTDOWN: Int = 6

    const val LOW_BATTERY_PERCENT: Int = 10
    const val SEVERE_LONG_EDGE: Int = 1280

    enum class Action {
        NONE,
        THROTTLE_LIGHT,
        THROTTLE_SEVERE,
        STOP_THERMAL,
        WARN_LOW_BATTERY
    }

    data class Input(
        val thermalStatus: Int,
        val powerSave: Boolean,
        val batteryPercent: Int,
        val charging: Boolean,
        val currentFps: Int,
        val currentBitrateBps: Int,
        val longEdge: Int
    )

    data class Decision(
        val action: Action,
        val fps: Int,
        val bitrateBps: Int,
        val maxLongEdge: Int?,
        val showUserWarning: Boolean,
        val stopReasonThermal: Boolean
    )

    fun decide(input: Input): Decision {
        if (input.thermalStatus >= STATUS_CRITICAL) {
            return Decision(
                action = Action.STOP_THERMAL,
                fps = 0,
                bitrateBps = 0,
                maxLongEdge = null,
                showUserWarning = true,
                stopReasonThermal = true
            )
        }

        var fps = input.currentFps
        var bitrate = input.currentBitrateBps
        var maxLong: Int? = null
        var action = Action.NONE
        var warn = false

        when {
            input.thermalStatus >= STATUS_SEVERE -> {
                action = Action.THROTTLE_SEVERE
                fps = minOf(fps, 15)
                maxLong = SEVERE_LONG_EDGE
                warn = true
            }
            input.thermalStatus >= STATUS_LIGHT -> {
                action = Action.THROTTLE_LIGHT
                fps = minOf(fps, 20)
                bitrate = (bitrate * 0.75).toInt()
            }
        }

        if (input.powerSave) {
            fps = minOf(fps, 15)
            if (action == Action.NONE) {
                action = Action.THROTTLE_SEVERE
            }
        }

        if (input.batteryPercent < LOW_BATTERY_PERCENT &&
            !input.charging
        ) {
            warn = true
            if (action == Action.NONE) {
                action = Action.WARN_LOW_BATTERY
            }
        }

        return Decision(
            action = action,
            fps = fps,
            bitrateBps = bitrate,
            maxLongEdge = maxLong,
            showUserWarning = warn,
            stopReasonThermal = false
        )
    }
}
