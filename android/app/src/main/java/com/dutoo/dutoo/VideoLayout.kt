package com.dutoo.dutoo

data class FittedVideo(
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int
)

object VideoLayout {
    /** Largest rectangle of the video's aspect that fits in the view. */
    fun fit(viewW: Int, viewH: Int, videoW: Int, videoH: Int): FittedVideo {
        if (viewW <= 0 || viewH <= 0 || videoW <= 0 || videoH <= 0) {
            return FittedVideo(0, 0, viewW.coerceAtLeast(0), viewH.coerceAtLeast(0))
        }
        // Spec 016 Decision 5 — integer upscale when possible, else 1:1 when
        // video fits, else aspect-correct letterbox (never stretch).
        preferIntegerScale(viewW, viewH, videoW, videoH)?.let { return it }
        preferOneToOne(viewW, viewH, videoW, videoH)?.let { return it }
        return letterboxFit(viewW, viewH, videoW, videoH)
    }

    /**
     * When video aspect equals view aspect and video pixels ≤ view pixels,
     * place a 1:1 surface centered (no fractional GPU scale).
     */
    fun preferOneToOne(
        viewW: Int,
        viewH: Int,
        videoW: Int,
        videoH: Int
    ): FittedVideo? {
        if (videoW > viewW || videoH > viewH) return null
        if (!sameAspect(viewW, viewH, videoW, videoH)) return null
        return FittedVideo(
            left = (viewW - videoW) / 2,
            top = (viewH - videoH) / 2,
            width = videoW,
            height = videoH
        )
    }

    /**
     * Integer-only upscale when the same integer factor fits both axes.
     */
    fun preferIntegerScale(
        viewW: Int,
        viewH: Int,
        videoW: Int,
        videoH: Int
    ): FittedVideo? {
        if (videoW <= 0 || videoH <= 0) return null
        val sx = viewW / videoW
        val sy = viewH / videoH
        val scale = minOf(sx, sy)
        if (scale < 2) return null
        val width = videoW * scale
        val height = videoH * scale
        return FittedVideo(
            left = (viewW - width) / 2,
            top = (viewH - height) / 2,
            width = width,
            height = height
        )
    }

    private fun letterboxFit(
        viewW: Int,
        viewH: Int,
        videoW: Int,
        videoH: Int
    ): FittedVideo {
        val videoWider = videoW.toLong() * viewH > viewW.toLong() * videoH
        return if (videoWider) {
            val height = (viewW.toLong() * videoH / videoW).toInt().coerceAtLeast(1)
            FittedVideo(0, (viewH - height) / 2, viewW, height)
        } else {
            val width = (viewH.toLong() * videoW / videoH).toInt().coerceAtLeast(1)
            FittedVideo((viewW - width) / 2, 0, width, viewH)
        }
    }

    private fun sameAspect(
        viewW: Int,
        viewH: Int,
        videoW: Int,
        videoH: Int
    ): Boolean {
        // Cross-multiply to avoid floats; allow 1px rounding slack via exact
        // reduced ratios when possible.
        return videoW.toLong() * viewH == viewW.toLong() * videoH
    }

    /**
     * Maps a touch in the full view to 0..1 inside the video.
     * Touches on the letterbox or pillarbox bars return null.
     */
    fun normalized(touchX: Float, touchY: Float, fit: FittedVideo): Pair<Float, Float>? {
        if (fit.width <= 0 || fit.height <= 0) return null
        if (touchX < fit.left || touchY < fit.top) return null
        if (touchX >= fit.left + fit.width || touchY >= fit.top + fit.height) return null
        val x = (touchX - fit.left) / fit.width
        val y = (touchY - fit.top) / fit.height
        return x.coerceIn(0f, 1f) to y.coerceIn(0f, 1f)
    }
}
