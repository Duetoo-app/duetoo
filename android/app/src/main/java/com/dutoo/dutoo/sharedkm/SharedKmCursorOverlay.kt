@file:Suppress("MagicNumber")

package com.dutoo.dutoo.sharedkm

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.View
import android.view.WindowManager

/**
 * Floating cursor overlay rendered via `TYPE_ACCESSIBILITY_OVERLAY` (Spec 026 D2=A).
 * Requires zero extra Android permissions beyond AccessibilityService and never intercepts touch.
 */
class SharedKmCursorOverlay(private val context: Context) {
    private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
    private var cursorView: PointerView? = null
    private var params: WindowManager.LayoutParams? = null

    fun showAt(px: Float, py: Float) {
        val wm = windowManager ?: return
        if (cursorView == null) {
            val density = context.resources.displayMetrics.density
            val sizePx = (24f * density).toInt().coerceAtLeast(24)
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
                x = px.toInt()
                y = py.toInt()
            }
            val view = PointerView(context)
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
        lp.x = px.toInt()
        lp.y = py.toInt()
        runCatching { wm.updateViewLayout(view, lp) }
    }

    fun hide() {
        val wm = windowManager ?: return
        val view = cursorView ?: return
        cursorView = null
        params = null
        runCatching { wm.removeView(view) }
    }

    private class PointerView(context: Context) : View(context) {
        private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.FILL
        }
        private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            style = Paint.Style.STROKE
            strokeWidth = 2.5f
            strokeJoin = Paint.Join.ROUND
        }
        private val arrowPath = Path()

        override fun onDraw(canvas: Canvas) {
            val w = width.toFloat()
            val h = height.toFloat()
            arrowPath.reset()
            arrowPath.moveTo(2f, 2f)
            arrowPath.lineTo(2f, h * 0.82f)
            arrowPath.lineTo(w * 0.28f, h * 0.62f)
            arrowPath.lineTo(w * 0.48f, h * 0.92f)
            arrowPath.lineTo(w * 0.62f, h * 0.84f)
            arrowPath.lineTo(w * 0.42f, h * 0.54f)
            arrowPath.lineTo(w * 0.72f, h * 0.52f)
            arrowPath.close()
            canvas.drawPath(arrowPath, fillPaint)
            canvas.drawPath(arrowPath, strokePaint)
        }
    }
}
