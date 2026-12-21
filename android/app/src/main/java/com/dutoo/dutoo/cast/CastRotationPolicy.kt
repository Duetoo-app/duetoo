@file:Suppress("ComplexCondition")

package com.dutoo.dutoo.cast

/**
 * Debounced size / rotation / single-app visibility (Spec 024 §3.6.7).
 */
class CastRotationPolicy(
    private val debounceMs: Long = 250L
) {
    data class Size(val width: Int, val height: Int)

    sealed class Decision {
        object Ignore : Decision()
        data class Pending(val untilMs: Long) : Decision()
        data class Reconfigure(
            val size: Size,
            val rotationDegrees: Int
        ) : Decision()
        data class ContentHidden(val hidden: Boolean) : Decision()
    }

    private var lastWidth: Int = -1
    private var lastHeight: Int = -1
    private var lastRotation: Int = -1
    private var pendingWidth: Int = -1
    private var pendingHeight: Int = -1
    private var pendingRotation: Int = -1
    private var pendingSinceMs: Long = -1L
    private var contentHidden: Boolean? = null

    fun onGeometry(
        width: Int,
        height: Int,
        rotationDegrees: Int,
        nowMs: Long
    ): Decision {
        val rot = normalizeRotation(rotationDegrees)
        if (width == lastWidth &&
            height == lastHeight &&
            rot == lastRotation &&
            pendingSinceMs < 0L
        ) {
            return Decision.Ignore
        }
        if (pendingSinceMs < 0L) {
            pendingWidth = width
            pendingHeight = height
            pendingRotation = rot
            pendingSinceMs = nowMs
            return Decision.Pending(nowMs + debounceMs)
        }
        pendingWidth = width
        pendingHeight = height
        pendingRotation = rot
        if (nowMs - pendingSinceMs < debounceMs) {
            return Decision.Pending(pendingSinceMs + debounceMs)
        }
        return commitPending()
    }

    /** Flush a pending change once the debounce elapsed. */
    fun tick(nowMs: Long): Decision {
        if (pendingSinceMs < 0L) return Decision.Ignore
        if (nowMs - pendingSinceMs < debounceMs) {
            return Decision.Pending(pendingSinceMs + debounceMs)
        }
        return commitPending()
    }

    fun onContentVisibility(visible: Boolean): Decision {
        val hidden = !visible
        if (contentHidden == hidden) return Decision.Ignore
        contentHidden = hidden
        return Decision.ContentHidden(hidden)
    }

    fun seed(width: Int, height: Int, rotationDegrees: Int) {
        lastWidth = width
        lastHeight = height
        lastRotation = normalizeRotation(rotationDegrees)
        pendingSinceMs = -1L
    }

    private fun commitPending(): Decision {
        val w = pendingWidth
        val h = pendingHeight
        val r = pendingRotation
        pendingSinceMs = -1L
        if (w == lastWidth && h == lastHeight && r == lastRotation) {
            return Decision.Ignore
        }
        lastWidth = w
        lastHeight = h
        lastRotation = r
        return Decision.Reconfigure(Size(w, h), r)
    }

    private fun normalizeRotation(degrees: Int): Int {
        var d = degrees % 360
        if (d < 0) d += 360
        return when (d) {
            in 45 until 135 -> 90
            in 135 until 225 -> 180
            in 225 until 315 -> 270
            else -> 0
        }
    }
}
