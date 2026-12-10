package com.dutoo.dutoo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Movie
import android.graphics.drawable.AnimationDrawable
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.graphics.drawable.TransitionDrawable
import android.provider.Settings
import android.widget.ImageView
import androidx.core.content.ContextCompat
import java.io.ByteArrayInputStream
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Plays the delivered lockup GIF once through the connected hold
 * ([AnimationPlayback.STOP_FRAME]), then settles on the static lockup.
 * Honors animator-duration-scale == 0 (reduced motion).
 *
 * Decodes only frames `0..STOP_FRAME` at the ImageView display width (not the
 * full 100-frame 1160×400 GIF into memory).
 */
@Suppress("DEPRECATION")
object BrandLockupPlayer {
    fun animatorDurationScale(context: Context): Float =
        Settings.Global.getFloat(
            context.contentResolver,
            Settings.Global.ANIMATOR_DURATION_SCALE,
            1f
        )

    fun bind(imageView: ImageView) {
        val context = imageView.context
        val staticDrawable = ContextCompat.getDrawable(context, R.drawable.ic_lockup)
            ?: return
        val scale = animatorDurationScale(context)
        if (!BrandLockup.shouldAnimate(scale)) {
            imageView.setImageDrawable(staticDrawable)
            return
        }

        // Wait for layout so we can decode at display size.
        imageView.post {
            val animation = decodeGifAnimation(context, targetWidthPx(imageView))
            if (animation == null) {
                imageView.setImageDrawable(staticDrawable)
                return@post
            }
            imageView.setImageDrawable(animation)
            animation.start()
            val durationMs = totalDurationMs(animation).coerceAtLeast(1)
            imageView.postDelayed(
                {
                    settleToStatic(imageView, animation, staticDrawable)
                },
                durationMs.toLong()
            )
        }
    }

    fun settleToStatic(
        imageView: ImageView,
        animation: AnimationDrawable,
        staticDrawable: Drawable
    ) {
        animation.stop()
        val settle = BrandLockup.settleMode(AnimationPlayback.holdFrameScoreOnInk)
        if (settle == BrandLockupSettle.CROSSFADE) {
            val last = animation.getFrame(animation.numberOfFrames - 1)
            val transition = TransitionDrawable(arrayOf(last, staticDrawable))
            transition.isCrossFadeEnabled = true
            imageView.setImageDrawable(transition)
            transition.startTransition(BrandLockup.crossfadeDurationMs)
        } else {
            imageView.setImageDrawable(staticDrawable)
        }
    }

    fun totalDurationMs(animation: AnimationDrawable): Int {
        var total = 0
        for (i in 0 until animation.numberOfFrames) {
            total += animation.getDuration(i)
        }
        return total
    }

    fun targetWidthPx(imageView: ImageView): Int {
        val laidOut = imageView.width
        if (laidOut > 0) return laidOut
        val density = imageView.resources.displayMetrics.density
        // activity_main maxWidth is 320dp for the lockup.
        return max(1, (320f * density).roundToInt())
    }

    fun decodeGifAnimation(context: Context, targetWidthPx: Int): AnimationDrawable? {
        val bytes = context.resources.openRawResource(R.raw.brand_lockup_anim).use { it.readBytes() }
        return decodeGifBytes(
            context = context,
            bytes = bytes,
            stopFrameInclusive = AnimationPlayback.STOP_FRAME,
            durationsMs = AnimationPlayback.DEFAULT_DURATIONS_MS,
            targetWidthPx = targetWidthPx
        )
    }

    fun decodeGifBytes(
        context: Context,
        bytes: ByteArray,
        stopFrameInclusive: Int = AnimationPlayback.STOP_FRAME,
        durationsMs: IntArray = AnimationPlayback.DEFAULT_DURATIONS_MS,
        targetWidthPx: Int
    ): AnimationDrawable? {
        val movie = Movie.decodeStream(ByteArrayInputStream(bytes)) ?: return null
        if (movie.duration() <= 0 || movie.width() <= 0 || movie.height() <= 0) {
            return null
        }
        val last = stopFrameInclusive.coerceIn(0, durationsMs.lastIndex)
        val srcW = movie.width()
        val srcH = movie.height()
        val dstW = targetWidthPx.coerceAtLeast(1).coerceAtMost(srcW)
        val dstH = max(1, (srcH * dstW.toFloat() / srcW.toFloat()).roundToInt())

        val animation = AnimationDrawable()
        animation.isOneShot = true
        val full = Bitmap.createBitmap(srcW, srcH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(full)
        var time = 0
        for (i in 0..last) {
            val duration = durationsMs[i].coerceAtLeast(1)
            // Seek to the middle of the frame's time slice for stable decode.
            val seek = (time + duration / 2).coerceAtMost(movie.duration() - 1)
            movie.setTime(seek)
            canvas.drawColor(android.graphics.Color.TRANSPARENT, android.graphics.PorterDuff.Mode.CLEAR)
            movie.draw(canvas, 0f, 0f)
            val frameBitmap = if (dstW == srcW && dstH == srcH) {
                full.copy(Bitmap.Config.ARGB_8888, false)
            } else {
                Bitmap.createScaledBitmap(full, dstW, dstH, true)
            }
            animation.addFrame(BitmapDrawable(context.resources, frameBitmap), duration)
            time += duration
        }
        return animation
    }
}
