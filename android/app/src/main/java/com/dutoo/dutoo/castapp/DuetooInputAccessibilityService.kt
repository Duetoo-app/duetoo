@file:Suppress("MagicNumber", "ReturnCount")

package com.dutoo.dutoo.castapp

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import com.dutoo.dutoo.protocol.CastKeyEvent
import com.dutoo.dutoo.protocol.CastNavAction
import com.dutoo.dutoo.protocol.CastPointerEvent
import com.dutoo.dutoo.protocol.ReverseCastInputInjector
import com.dutoo.dutoo.protocol.ReverseCastKeyAction
import com.dutoo.dutoo.protocol.ReverseCastLogicalKey
import com.dutoo.dutoo.protocol.ReverseCastNavActionType
import com.dutoo.dutoo.protocol.ReverseCastPointerAction
import com.dutoo.dutoo.protocol.SharedKmEdge
import com.dutoo.dutoo.protocol.SharedKmEnter
import com.dutoo.dutoo.protocol.SharedKmLeave
import com.dutoo.dutoo.protocol.SharedKmPointerAction
import com.dutoo.dutoo.protocol.SharedKmPointerEvent
import com.dutoo.dutoo.protocol.SharedKmReceiver
import com.dutoo.dutoo.sharedkm.SharedKmControl
import com.dutoo.dutoo.sharedkm.SharedKmCursorOverlay
import kotlin.math.hypot

/**
 * Standard Mode input backend for Spec 025.
 *
 * Strictly enforces `android:canRetrieveWindowContent="false"`: never reads window
 * content, accessibility nodes, passwords, or clipboard. Only dispatches touch
 * gestures and global navigation actions while a Spec 024 reverse-cast session is live.
 */
class DuetooInputAccessibilityService :
    AccessibilityService(),
    ReverseCastInputInjector,
    SharedKmReceiver {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var cursorOverlay: SharedKmCursorOverlay? = null
    private var activeStroke: GestureDescription.StrokeDescription? = null
    private var strokeInFlight: Boolean = false
    private var pendingMove: Pair<Float, Float>? = null
    private var pendingFinish: Pair<Float, Float>? = null
    private var lastX: Float = 0f
    private var lastY: Float = 0f
    private var lastScrollDispatchMs: Long = 0L
    private var gestureBusyUntilMs: Long = 0L

    private val gestureCallback = object : GestureResultCallback() {
        override fun onCompleted(gestureDescription: GestureDescription?) {
            gestureBusyUntilMs = 0L
        }

        override fun onCancelled(gestureDescription: GestureDescription?) {
            gestureBusyUntilMs = 0L
        }
    }

    private val strokeWatchdog = Runnable {
        finishActiveStroke(lastX, lastY)
    }

    private val strokeCallback = object : GestureResultCallback() {
        override fun onCompleted(gestureDescription: GestureDescription?) {
            strokeInFlight = false
            flushQueuedStroke()
        }

        override fun onCancelled(gestureDescription: GestureDescription?) {
            strokeInFlight = false
            pendingMove = null
            pendingFinish = null
            activeStroke = null
            mainHandler.removeCallbacks(strokeWatchdog)
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        activeService = this
        cursorOverlay = SharedKmCursorOverlay(this)
        ReverseCastInputControl.onAccessibilityConnected(this)
        SharedKmControl.onAccessibilityConnected(this)
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        if (activeService === this) activeService = null
        onCancelAll()
        mainHandler.post { cursorOverlay?.hide() }
        ReverseCastInputControl.onAccessibilityDisconnected()
        SharedKmControl.onAccessibilityDisconnected()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (activeService === this) activeService = null
        onCancelAll()
        cursorOverlay?.hide()
        ReverseCastInputControl.onAccessibilityDisconnected()
        SharedKmControl.onAccessibilityDisconnected()
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) = Unit

    override fun onInterrupt() {
        onCancelAll()
    }

    override fun onPointer(event: CastPointerEvent) {
        mainHandler.post { handlePointerOnMain(event) }
    }

    override fun onEnter(enter: SharedKmEnter) {
        mainHandler.post {
            val (normX, normY) = when (enter.edge) {
                SharedKmEdge.RIGHT -> 0 to enter.entryNorm
                SharedKmEdge.LEFT -> 65_535 to enter.entryNorm
                SharedKmEdge.TOP -> enter.entryNorm to 65_535
                SharedKmEdge.BOTTOM -> enter.entryNorm to 0
            }
            val (px, py) = toDisplayPixels(normX, normY)
            if (enter.cursorVisible) {
                cursorOverlay?.showAt(px, py)
            }
        }
    }

    override fun onLeave(leave: SharedKmLeave) {
        mainHandler.post {
            mainHandler.removeCallbacks(strokeWatchdog)
            finishActiveStroke(lastX, lastY)
            cursorOverlay?.setPressed(false)
            cursorOverlay?.hide()
        }
    }

    override fun onPointer(event: SharedKmPointerEvent) {
        mainHandler.post {
            val (px, py) = toDisplayPixels(event.normX, event.normY)
            cursorOverlay?.showAt(px, py)
            when (event.action) {
                SharedKmPointerAction.MOVE -> if (activeStroke != null) continueStrokeTo(px, py)
                SharedKmPointerAction.DOWN -> {
                    cursorOverlay?.setPressed(true)
                    beginStroke(px, py)
                }
                SharedKmPointerAction.UP -> {
                    cursorOverlay?.setPressed(false)
                    finishActiveStroke(px, py)
                }
                SharedKmPointerAction.CANCEL -> {
                    cursorOverlay?.setPressed(false)
                    mainHandler.removeCallbacks(strokeWatchdog)
                    finishActiveStroke(lastX, lastY)
                }
                SharedKmPointerAction.SCROLL -> dispatchScroll(px, py, event.deltaX, event.deltaY)
                SharedKmPointerAction.RIGHT_CLICK -> performGlobalAction(GLOBAL_ACTION_BACK)
            }
        }
    }

    override fun onKey(event: CastKeyEvent) {
        mainHandler.post { handleKeyOnMain(event) }
    }

    override fun onNav(action: CastNavAction) {
        mainHandler.post { handleNavOnMain(action) }
    }

    override fun onCancelAll() {
        mainHandler.post {
            mainHandler.removeCallbacks(strokeWatchdog)
            finishActiveStroke(lastX, lastY)
            cursorOverlay?.setPressed(false)
            cursorOverlay?.hide()
        }
    }

    private fun handlePointerOnMain(event: CastPointerEvent) {
        val (px, py) = toDisplayPixels(event.normX, event.normY)
        when (event.action) {
            ReverseCastPointerAction.DOWN -> beginStroke(px, py)
            ReverseCastPointerAction.MOVE -> continueStrokeTo(px, py)
            ReverseCastPointerAction.UP -> finishActiveStroke(px, py)
            ReverseCastPointerAction.CANCEL -> {
                mainHandler.removeCallbacks(strokeWatchdog)
                finishActiveStroke(lastX, lastY)
            }
            ReverseCastPointerAction.SCROLL -> dispatchScroll(px, py, event.deltaX, event.deltaY)
        }
    }

    private fun beginStroke(px: Float, py: Float) {
        if (activeStroke != null) {
            finishActiveStroke(lastX, lastY)
        }
        pendingMove = null
        pendingFinish = null
        lastX = px
        lastY = py
        val path = Path().apply { moveTo(px, py) }
        val stroke = GestureDescription.StrokeDescription(
            path,
            0L,
            CONTINUATION_STEP_MS,
            true
        )
        activeStroke = stroke
        strokeInFlight = true
        armWatchdog()
        dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), strokeCallback, null)
    }

    private fun continueStrokeTo(px: Float, py: Float) {
        val current = activeStroke ?: return
        armWatchdog()
        if (hypot(px - lastX, py - lastY) < MIN_MOVE_PX) return
        if (strokeInFlight) {
            pendingMove = px to py
            return
        }
        dispatchContinue(current, px, py)
    }

    private fun dispatchContinue(
        current: GestureDescription.StrokeDescription,
        px: Float,
        py: Float
    ) {
        val path = Path().apply {
            moveTo(lastX, lastY)
            lineTo(px, py)
        }
        val next = current.continueStroke(path, 0L, CONTINUATION_STEP_MS, true)
        activeStroke = next
        lastX = px
        lastY = py
        strokeInFlight = true
        dispatchGesture(GestureDescription.Builder().addStroke(next).build(), strokeCallback, null)
    }

    private fun finishActiveStroke(px: Float, py: Float) {
        mainHandler.removeCallbacks(strokeWatchdog)
        val current = activeStroke ?: return
        if (strokeInFlight) {
            pendingMove = null
            pendingFinish = px to py
            return
        }
        dispatchFinal(current, px, py)
    }

    private fun dispatchFinal(
        current: GestureDescription.StrokeDescription,
        px: Float,
        py: Float
    ) {
        activeStroke = null
        pendingMove = null
        pendingFinish = null
        val path = Path().apply {
            moveTo(lastX, lastY)
            if (hypot(px - lastX, py - lastY) >= MIN_MOVE_PX) {
                lineTo(px, py)
            }
        }
        val finalStroke = current.continueStroke(path, 0L, FINAL_STEP_MS, false)
        val gesture = GestureDescription.Builder().addStroke(finalStroke).build()
        gestureBusyUntilMs = System.currentTimeMillis() + FINAL_STEP_MS + GESTURE_SETTLE_MS
        if (!dispatchGesture(gesture, gestureCallback, mainHandler)) {
            gestureBusyUntilMs = 0L
        }
    }

    private fun flushQueuedStroke() {
        val current = activeStroke ?: return
        val finish = pendingFinish
        if (finish != null) {
            pendingFinish = null
            dispatchFinal(current, finish.first, finish.second)
            return
        }
        val move = pendingMove
        if (move != null) {
            pendingMove = null
            if (hypot(move.first - lastX, move.second - lastY) >= MIN_MOVE_PX) {
                dispatchContinue(current, move.first, move.second)
            }
        }
    }

    private fun armWatchdog() {
        mainHandler.removeCallbacks(strokeWatchdog)
        mainHandler.postDelayed(strokeWatchdog, STROKE_WATCHDOG_MS)
    }

    private fun dispatchScroll(px: Float, py: Float, deltaX: Int, deltaY: Int) {
        val now = System.currentTimeMillis()
        if (now - lastScrollDispatchMs < SCROLL_COOLDOWN_MS || now < gestureBusyUntilMs) return
        val (w, h) = displaySize()
        val dx = (deltaX * SCROLL_SCALE).coerceIn(-w * 0.35f, w * 0.35f)
        val dy = (deltaY * SCROLL_SCALE).coerceIn(-h * 0.35f, h * 0.35f)
        val endX = (px + dx).coerceIn(1f, (w - 1).toFloat())
        val endY = (py + dy).coerceIn(1f, (h - 1).toFloat())
        if (hypot(endX - px, endY - py) < 4f) return
        lastScrollDispatchMs = now
        val path = Path().apply {
            moveTo(px, py)
            lineTo(endX, endY)
        }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0L, SCROLL_DURATION_MS))
            .build()
        gestureBusyUntilMs = now + SCROLL_DURATION_MS + GESTURE_SETTLE_MS
        if (!dispatchGesture(gesture, gestureCallback, mainHandler)) {
            gestureBusyUntilMs = 0L
        }
    }

    private fun handleNavOnMain(action: CastNavAction) {
        val global = when (action.action) {
            ReverseCastNavActionType.BACK -> GLOBAL_ACTION_BACK
            ReverseCastNavActionType.HOME -> GLOBAL_ACTION_HOME
            ReverseCastNavActionType.RECENTS -> GLOBAL_ACTION_RECENTS
            ReverseCastNavActionType.NOTIFICATIONS -> GLOBAL_ACTION_NOTIFICATIONS
        }
        performGlobalAction(global)
    }

    private fun handleKeyOnMain(event: CastKeyEvent) {
        if (event.action == ReverseCastKeyAction.UP) return
        // Standard Mode never inspects window content or modifies clipboard (Spec 025 G3).
        // Only Escape -> Back is dispatched via global action; full text entry uses Enhanced Mode.
        if (event.logicalKey == ReverseCastLogicalKey.ESCAPE) {
            performGlobalAction(GLOBAL_ACTION_BACK)
        }
    }

    private fun toDisplayPixels(normX: Int, normY: Int): Pair<Float, Float> {
        val (w, h) = displaySize()
        val x = (normX.coerceIn(0, 65_535) / 65_535f) * (w - 1).coerceAtLeast(1)
        val y = (normY.coerceIn(0, 65_535) / 65_535f) * (h - 1).coerceAtLeast(1)
        return x to y
    }

    private fun displaySize(): Pair<Int, Int> {
        val wm = getSystemService(WINDOW_SERVICE) as? WindowManager
        if (wm != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val bounds = wm.currentWindowMetrics.bounds
            if (bounds.width() > 0 && bounds.height() > 0) {
                return bounds.width() to bounds.height()
            }
        }
        val m = resources.displayMetrics
        return m.widthPixels.coerceAtLeast(1) to m.heightPixels.coerceAtLeast(1)
    }

    companion object {
        @Volatile
        var activeService: DuetooInputAccessibilityService? = null
            private set

        private const val MIN_MOVE_PX = 2f
        private const val CONTINUATION_STEP_MS = 16L
        private const val FINAL_STEP_MS = 20L
        private const val STROKE_WATCHDOG_MS = 2_000L
        private const val SCROLL_COOLDOWN_MS = 220L
        private const val SCROLL_DURATION_MS = 90L
        private const val GESTURE_SETTLE_MS = 40L
        private const val SCROLL_SCALE = 12f
    }
}
