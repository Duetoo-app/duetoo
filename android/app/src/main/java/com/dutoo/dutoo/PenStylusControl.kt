package com.dutoo.dutoo

import android.view.MotionEvent
import com.dutoo.dutoo.protocol.ControlCapabilityHandler
import com.dutoo.dutoo.protocol.ControlPolicyRegistry
import com.dutoo.dutoo.protocol.FileTransferControl
import com.dutoo.dutoo.protocol.PalmRejectionGate
import com.dutoo.dutoo.protocol.PenAction
import com.dutoo.dutoo.protocol.PenButtonMask
import com.dutoo.dutoo.protocol.PenEvent
import com.dutoo.dutoo.protocol.PenMoveCoalescer
import com.dutoo.dutoo.protocol.PenStylusHandler
import com.dutoo.dutoo.protocol.PenTiltMath
import com.dutoo.dutoo.protocol.PenToolType

/**
 * Process-wide bridge for Spec 028 (`0x0034 PEN_STYLUS`) on Android.
 *
 * Converts active stylus [MotionEvent] touch and hover samples into wire [PenEvent]s
 * and drives [PalmRejectionGate] so resting palms never cause stray finger clicks.
 */
object PenStylusControl {
    val palmRejectionGate = PalmRejectionGate()
    private val moveCoalescer = PenMoveCoalescer()

    @Volatile
    var activeHandler: PenStylusHandler? = null
        private set

    fun augment(
        handlers: List<ControlCapabilityHandler>,
        registry: ControlPolicyRegistry
    ): List<ControlCapabilityHandler> {
        PenStylusHandler.registerPolicy(registry)
        val handler = PenStylusHandler(
            onConfigChanged = { config ->
                palmRejectionGate.enabled = config.palmRejection
                if (!config.enabled) {
                    palmRejectionGate.reset()
                    moveCoalescer.reset()
                }
            }
        )
        activeHandler = handler
        moveCoalescer.reset()
        palmRejectionGate.reset()
        return handlers + handler
    }

    fun isStylusEvent(event: MotionEvent): Boolean {
        if (event.pointerCount <= 0) return false
        val tool = event.getToolType(0)
        return tool == MotionEvent.TOOL_TYPE_STYLUS || tool == MotionEvent.TOOL_TYPE_ERASER
    }

    fun shouldSuppressFingerTouch(nowMs: Long): Boolean =
        palmRejectionGate.shouldSuppressFingerTouch(nowMs)

    fun handleStylusMotion(event: MotionEvent, normX: Float, normY: Float): Boolean {
        val penEvent = toPenEvent(event, normX, normY) ?: return false
        palmRejectionGate.onStylusAction(penEvent.action, event.eventTime)
        val handler = activeHandler
        if (handler == null || !handler.currentConfig.enabled) return false
        if (!moveCoalescer.shouldSend(penEvent)) return true
        var sent = false
        FileTransferControl.withControlGuard {
            sent = handler.sendPenEvent(penEvent)
        }
        if (sent) {
            FileTransferControl.flushPending()
        }
        return sent
    }

    fun toPenEvent(event: MotionEvent, normX: Float, normY: Float): PenEvent? {
        val action = mapAction(event.actionMasked) ?: return null
        val toolType = if (event.getToolType(0) == MotionEvent.TOOL_TYPE_ERASER) {
            PenToolType.ERASER
        } else {
            PenToolType.PEN
        }
        var buttons = 0
        if ((event.buttonState and MotionEvent.BUTTON_STYLUS_PRIMARY) != 0) {
            buttons = buttons or PenButtonMask.PRIMARY_BARREL
        }
        if ((event.buttonState and MotionEvent.BUTTON_STYLUS_SECONDARY) != 0) {
            buttons = buttons or PenButtonMask.SECONDARY_BARREL
        }
        val (tiltX, tiltY) = PenTiltMath.polarToCartesian(
            tiltRad = event.getAxisValue(MotionEvent.AXIS_TILT),
            orientationRad = event.getAxisValue(MotionEvent.AXIS_ORIENTATION)
        )
        val pressure = if (action.isContact) {
            PenTiltMath.normalizePressure(event.pressure)
        } else {
            0
        }
        return PenEvent(
            action = action,
            toolType = toolType,
            buttons = buttons,
            normX = PenTiltMath.normalizeCoord(normX),
            normY = PenTiltMath.normalizeCoord(normY),
            pressure = pressure,
            tiltX = tiltX,
            tiltY = tiltY,
            timestampMs = event.eventTime and 0xFFFF_FFFFL
        )
    }

    private fun mapAction(actionMasked: Int): PenAction? = when (actionMasked) {
        MotionEvent.ACTION_HOVER_ENTER -> PenAction.HOVER_ENTER
        MotionEvent.ACTION_HOVER_MOVE -> PenAction.HOVER_MOVE
        MotionEvent.ACTION_HOVER_EXIT -> PenAction.HOVER_EXIT
        MotionEvent.ACTION_DOWN -> PenAction.DOWN
        MotionEvent.ACTION_MOVE -> PenAction.MOVE
        MotionEvent.ACTION_UP -> PenAction.UP
        MotionEvent.ACTION_CANCEL -> PenAction.CANCEL
        else -> null
    }
}
