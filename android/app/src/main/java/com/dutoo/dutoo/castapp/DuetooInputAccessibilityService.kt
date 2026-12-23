@file:Suppress("MagicNumber", "ReturnCount")

package com.dutoo.dutoo.castapp

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ClipData
import android.content.ClipboardManager
import android.graphics.Path
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import com.dutoo.dutoo.protocol.CastKeyEvent
import com.dutoo.dutoo.protocol.CastNavAction
import com.dutoo.dutoo.protocol.CastPointerEvent
import com.dutoo.dutoo.protocol.ReverseCastInputInjector
import com.dutoo.dutoo.protocol.ReverseCastKeyAction
import com.dutoo.dutoo.protocol.ReverseCastLogicalKey
import com.dutoo.dutoo.protocol.ReverseCastNavActionType
import com.dutoo.dutoo.protocol.ReverseCastPointerAction
import kotlin.math.hypot

/**
 * Standard Mode input backend for Spec 025.
 * Only executes gestures/keys routed by [ReverseCastInputControl] while a Spec 024
 * reverse-cast session is live. Never inspects or transmits screen content.
 */
class DuetooInputAccessibilityService : AccessibilityService(), ReverseCastInputInjector {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val activePoints = ArrayList<Pair<Float, Float>>()
    private var downTimeMs: Long = 0L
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

    override fun onServiceConnected() {
        super.onServiceConnected()
        ReverseCastInputControl.onAccessibilityConnected(this)
    }

    override fun onUnbind(intent: android.content.Intent?): Boolean {
        ReverseCastInputControl.onAccessibilityDisconnected()
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        ReverseCastInputControl.onAccessibilityDisconnected()
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) = Unit

    override fun onInterrupt() {
        onCancelAll()
    }

    override fun onPointer(event: CastPointerEvent) {
        mainHandler.post { handlePointerOnMain(event) }
    }

    override fun onKey(event: CastKeyEvent) {
        mainHandler.post { handleKeyOnMain(event) }
    }

    override fun onNav(action: CastNavAction) {
        mainHandler.post { handleNavOnMain(action) }
    }

    override fun onCancelAll() {
        mainHandler.post { activePoints.clear() }
    }

    private fun handlePointerOnMain(event: CastPointerEvent) {
        val (px, py) = toDisplayPixels(event.normX, event.normY)
        when (event.action) {
            ReverseCastPointerAction.DOWN -> {
                activePoints.clear()
                activePoints.add(px to py)
                downTimeMs = System.currentTimeMillis()
            }
            ReverseCastPointerAction.MOVE -> {
                if (activePoints.isEmpty()) return
                val last = activePoints.last()
                if (hypot(px - last.first, py - last.second) >= 4f && activePoints.size < MAX_PATH_POINTS) {
                    activePoints.add(px to py)
                }
            }
            ReverseCastPointerAction.UP -> {
                if (activePoints.isEmpty()) return
                activePoints.add(px to py)
                val durationMs = (System.currentTimeMillis() - downTimeMs).coerceIn(45L, 1_500L)
                dispatchStroke(ArrayList(activePoints), durationMs)
                activePoints.clear()
            }
            ReverseCastPointerAction.CANCEL -> activePoints.clear()
            ReverseCastPointerAction.SCROLL -> dispatchScroll(px, py, event.deltaX, event.deltaY)
        }
    }

    private fun dispatchStroke(points: List<Pair<Float, Float>>, durationMs: Long) {
        if (points.isEmpty()) return
        val first = points.first()
        val last = points.last()
        val path = Path().apply {
            moveTo(first.first, first.second)
            if (hypot(last.first - first.first, last.second - first.second) >= TAP_SLOP_PX) {
                for (index in 1 until points.size) {
                    val p = points[index]
                    lineTo(p.first, p.second)
                }
            }
        }
        val gesture = GestureDescription.Builder()
            .addStroke(GestureDescription.StrokeDescription(path, 0L, durationMs))
            .build()
        gestureBusyUntilMs = System.currentTimeMillis() + durationMs + GESTURE_SETTLE_MS
        if (!dispatchGesture(gesture, gestureCallback, mainHandler)) {
            gestureBusyUntilMs = 0L
        }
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
        if (event.logicalKey == ReverseCastLogicalKey.ESCAPE) {
            performGlobalAction(GLOBAL_ACTION_BACK)
            return
        }
        val focused = findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: return
        try {
            when {
                event.action == ReverseCastKeyAction.TEXT && event.text.isNotEmpty() -> {
                    pasteText(focused, event.text)
                }
                event.logicalKey == ReverseCastLogicalKey.BACKSPACE -> {
                    deleteLastChar(focused)
                }
                event.logicalKey == ReverseCastLogicalKey.ENTER -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        focused.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.id)
                    }
                }
            }
        } finally {
            focused.recycle()
        }
    }

    private fun pasteText(node: AccessibilityNodeInfo, text: String) {
        val cm = getSystemService(CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        cm.setPrimaryClip(ClipData.newPlainText("duetoo-key", text))
        node.performAction(AccessibilityNodeInfo.ACTION_PASTE)
    }

    private fun deleteLastChar(node: AccessibilityNodeInfo) {
        val existing = node.text?.toString() ?: return
        if (existing.isEmpty()) return
        val updated = existing.dropLast(1)
        val args = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, updated)
        }
        node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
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
        private const val MAX_PATH_POINTS = 64
        private const val TAP_SLOP_PX = 14f
        private const val SCROLL_COOLDOWN_MS = 220L
        private const val SCROLL_DURATION_MS = 90L
        private const val GESTURE_SETTLE_MS = 40L
        private const val SCROLL_SCALE = 12f
    }
}
