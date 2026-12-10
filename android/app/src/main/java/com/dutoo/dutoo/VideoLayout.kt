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
        val videoWider = videoW.toLong() * viewH > viewW.toLong() * videoH
        return if (videoWider) {
            val height = (viewW.toLong() * videoH / videoW).toInt().coerceAtLeast(1)
            FittedVideo(0, (viewH - height) / 2, viewW, height)
        } else {
            val width = (viewH.toLong() * videoW / videoH).toInt().coerceAtLeast(1)
            FittedVideo((viewW - width) / 2, 0, width, viewH)
        }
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
