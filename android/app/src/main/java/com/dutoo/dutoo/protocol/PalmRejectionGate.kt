package com.dutoo.dutoo.protocol

import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Automatic palm rejection gate (Spec 028 D2=A).
 *
 * Suppresses finger touch input while an active stylus is hovering or touching
 * the glass, plus a [cooldownMs] grace window (default 250 ms) after lift.
 */
class PalmRejectionGate(
    private val cooldownMs: Long = DEFAULT_COOLDOWN_MS
) {
    var enabled: Boolean = true
    var stylusActive: Boolean = false
        private set
    private var lastStylusLiftMs: Long = Long.MIN_VALUE

    fun onStylusAction(action: PenAction, nowMs: Long) {
        when (action) {
            PenAction.HOVER_ENTER,
            PenAction.HOVER_MOVE,
            PenAction.DOWN,
            PenAction.MOVE -> stylusActive = true
            PenAction.UP,
            PenAction.HOVER_EXIT,
            PenAction.CANCEL -> {
                stylusActive = false
                lastStylusLiftMs = nowMs
            }
        }
    }

    fun shouldSuppressFingerTouch(nowMs: Long): Boolean {
        if (!enabled) return false
        if (stylusActive) return true
        if (lastStylusLiftMs == Long.MIN_VALUE) return false
        val elapsed = nowMs - lastStylusLiftMs
        return elapsed in 0 until cooldownMs
    }

    fun reset() {
        stylusActive = false
        lastStylusLiftMs = Long.MIN_VALUE
    }

    companion object {
        const val DEFAULT_COOLDOWN_MS = 250L
    }
}

/** Pure math helpers for converting Android stylus axes to Spec 028 wire units. */
object PenTiltMath {
    private const val RAD_TO_DEG = 180.0 / Math.PI
    private const val MAX_TILT = 90
    private const val MAX_U16 = 65535f

    /**
     * Converts Android polar `(AXIS_TILT, AXIS_ORIENTATION)` in radians into
     * Cartesian `(tiltX, tiltY)` in degrees `[-90, 90]`.
     */
    fun polarToCartesian(tiltRad: Float, orientationRad: Float): Pair<Int, Int> {
        if (!tiltRad.isFinite() || !orientationRad.isFinite() || tiltRad <= 0f) {
            return 0 to 0
        }
        val clampedTilt = tiltRad.toDouble().coerceIn(0.0, Math.PI / 2.0)
        val sinTilt = sin(clampedTilt)
        val orient = orientationRad.toDouble()
        val xDeg = (asin((sinTilt * sin(orient)).coerceIn(-1.0, 1.0)) * RAD_TO_DEG).roundToInt()
        val yDeg = (asin((-sinTilt * cos(orient)).coerceIn(-1.0, 1.0)) * RAD_TO_DEG).roundToInt()
        return xDeg.coerceIn(-MAX_TILT, MAX_TILT) to yDeg.coerceIn(-MAX_TILT, MAX_TILT)
    }

    /** Linear 0..65535 pressure passthrough (Spec 028 D4=A). */
    fun normalizePressure(rawPressure: Float): Int {
        if (!rawPressure.isFinite()) return 0
        return (rawPressure.coerceIn(0f, 1f) * MAX_U16).roundToInt()
    }

    /** Clamps a normalized `0..1` screen coordinate to `0..65535`. */
    fun normalizeCoord(norm: Float): Int {
        if (!norm.isFinite()) return 0
        return (norm.coerceIn(0f, 1f) * MAX_U16).roundToInt()
    }
}

/**
 * Coalesces high-frequency stylus `MOVE` / `HOVER_MOVE` samples (120–240 Hz on
 * active pens) down to ~60 Hz so they stay well below `ControlChannelConfig.ratePerSecond`,
 * while immediately passing state transitions, barrel button changes, and eraser flips.
 */
class PenMoveCoalescer(
    private val intervalMs: Long = DEFAULT_INTERVAL_MS
) {
    private var lastMoveSentMs: Long = Long.MIN_VALUE
    private var lastButtons: Int = 0
    private var lastToolType: PenToolType? = null

    fun shouldSend(event: PenEvent): Boolean {
        val isMove = event.action == PenAction.MOVE || event.action == PenAction.HOVER_MOVE
        val stateChanged = event.buttons != lastButtons || event.toolType != lastToolType
        if (!isMove) {
            lastMoveSentMs = Long.MIN_VALUE
            lastButtons = event.buttons
            lastToolType = event.toolType
            return true
        }
        val elapsed = event.timestampMs - lastMoveSentMs
        val withinWindow = lastMoveSentMs != Long.MIN_VALUE && elapsed in 0 until intervalMs
        if (withinWindow && !stateChanged) {
            return false
        }
        lastMoveSentMs = event.timestampMs
        lastButtons = event.buttons
        lastToolType = event.toolType
        return true
    }

    fun reset() {
        lastMoveSentMs = Long.MIN_VALUE
        lastButtons = 0
        lastToolType = null
    }

    companion object {
        const val DEFAULT_INTERVAL_MS = 16L
    }
}
