@file:Suppress("MagicNumber")

package com.dutoo.dutoo.sharedkm

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.View
import android.view.WindowManager

/**
 * Circular touch-pad cursor overlay rendered via `TYPE_ACCESSIBILITY_OVERLAY` (Spec 026 D2=A).
 * Feels native to Android touch gestures (like iPadOS Universal Control), requires zero extra
 * OS permissions beyond AccessibilityService, and never intercepts touch.
 */
class SharedKmCursorOverlay(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
    private var cursorView: CircleCursorView? = null
    private var params: WindowManager.LayoutParams? = null
    private var halfSizePx: Int = 12

    fun showAt(px: Float, py: Float) {
        val wm = windowManager ?: return
        if (cursorView == null) {
            val density = context.resources.displayMetrics.density
            val sizePx = (24f * density).toInt().coerceAtLeast(24)
            halfSizePx = sizePx / 2
            val lp = WindowManager.LayoutParams(
                sizePx,
                sizePx,
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.START
                x = px.toInt() - halfSizePx
                y = py.toInt() - halfSizePx
            }
            val view = CircleCursorView(context)
            runCatching {
                wm.addView(view, lp)
                cursorView = view
                params = lp
            }
        } else {
            moveTo(px, py)
        }
    }

    fun moveTo(px: Float, py: Float) {
        val wm = windowManager ?: return
        val view = cursorView ?: return
        val lp = params ?: return
        lp.x = px.toInt() - halfSizePx
        lp.y = py.toInt() - halfSizePx
        runCatching { wm.updateViewLayout(view, lp) }
    }

    fun setPressed(pressed: Boolean) {
        cursorView?.setCursorPressed(pressed)
    }

    fun hide() {
        val wm = windowManager ?: return
        val view = cursorView ?: return
        cursorView = null
        params = null
        runCatching { wm.removeView(view) }
    }

    private class CircleCursorView(context: Context) : View(context) {
        private var cursorPressed = false
        private val density = context.resources.displayMetrics.density

        private val shadowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(48, 0, 0, 0)
            style = Paint.Style.STROKE
            strokeWidth = 2.5f * density
        }
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }
        private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.6f * density
        }
        private val centerDotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
        }

        fun setCursorPressed(pressed: Boolean) {
            if (cursorPressed == pressed) return
            cursorPressed = pressed
            invalidate()
        }

        override fun onDraw(canvas: Canvas) {
            val cx = width * 0.5f
            val cy = height * 0.5f
            val maxR = minOf(cx, cy) - 2.5f * density
            val radius = if (cursorPressed) maxR * 0.80f else maxR
            if (cursorPressed) {
                fillPaint.color = Color.argb(120, 231, 161, 90)
                ringPaint.color = Color.argb(245, 231, 161, 90)
                centerDotPaint.color = Color.argb(230, 244, 241, 234)
            } else {
                fillPaint.color = Color.argb(95, 244, 241, 234)
                ringPaint.color = Color.argb(210, 244, 241, 234)
                centerDotPaint.color = Color.argb(180, 231, 161, 90)
            }
            canvas.drawCircle(cx, cy, radius, shadowPaint)
            canvas.drawCircle(cx, cy, radius, fillPaint)
            canvas.drawCircle(cx, cy, radius, ringPaint)
            canvas.drawCircle(cx, cy, 2.2f * density, centerDotPaint)
        }
    }
}
