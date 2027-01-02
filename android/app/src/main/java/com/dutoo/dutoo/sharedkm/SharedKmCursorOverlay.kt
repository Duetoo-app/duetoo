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
import android.widget.FrameLayout

/**
 * Circular touch-pad cursor overlay rendered via `TYPE_ACCESSIBILITY_OVERLAY` (Spec 026 / Spec 061).
 *
 * Spec 061 optimization: attaches ONE static full-screen transparent container once and moves
 * the cursor child view via GPU `translationX` / `translationY` (RenderThread matrix transform,
 * < 0.1ms) instead of calling `WindowManager.updateViewLayout()` on every mouse move (which
 * triggered a 5-15ms Binder IPC + SurfaceFlinger global relayout at 60Hz).
 */
class SharedKmCursorOverlay(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
    private var container: FrameLayout? = null
    private var cursorView: CircleCursorView? = null
    private var halfSizePx: Float = 12f

    fun showAt(px: Float, py: Float) {
        val wm = windowManager ?: return
        if (container == null) {
            val density = context.resources.displayMetrics.density
            val sizePx = (24f * density).toInt().coerceAtLeast(24)
            halfSizePx = sizePx * 0.5f

            val root = FrameLayout(context).apply {
                clipChildren = false
                clipToPadding = false
            }
            val view = CircleCursorView(context).apply {
                translationX = px - halfSizePx
                translationY = py - halfSizePx
            }
            root.addView(view, FrameLayout.LayoutParams(sizePx, sizePx))

            val lp = WindowManager.LayoutParams(
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.MATCH_PARENT,
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                    WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                    WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.START
            }
            runCatching {
                wm.addView(root, lp)
                container = root
                cursorView = view
            }
        } else {
            moveTo(px, py)
        }
    }

    fun moveTo(px: Float, py: Float) {
        val view = cursorView ?: return
        view.translationX = px - halfSizePx
        view.translationY = py - halfSizePx
    }

    fun setPressed(pressed: Boolean) {
        cursorView?.setCursorPressed(pressed)
    }

    fun hide() {
        val wm = windowManager ?: return
        val root = container ?: return
        container = null
        cursorView = null
        runCatching { wm.removeView(root) }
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
