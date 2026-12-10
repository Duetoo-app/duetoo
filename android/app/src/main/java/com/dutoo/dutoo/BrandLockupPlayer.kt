package com.dutoo.dutoo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Movie
import android.graphics.drawable.AnimationDrawable
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.provider.Settings
import android.widget.ImageView
import androidx.core.content.ContextCompat
import java.io.ByteArrayInputStream

/**
 * Plays the delivered lockup GIF once on the home screen, then settles on the
 * static lockup drawable. Honors animator-duration-scale == 0 (reduced motion).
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

        val animation = decodeGifAnimation(context)
        if (animation == null) {
            imageView.setImageDrawable(staticDrawable)
            return
        }

        imageView.setImageDrawable(animation)
        animation.start()
        // Settle exactly on the static lockup after the delivered duration.
        val durationMs = totalDurationMs(animation).coerceAtLeast(1)
        imageView.postDelayed(
            {
                animation.stop()
                imageView.setImageDrawable(staticDrawable)
            },
            durationMs.toLong()
        )
    }

    fun totalDurationMs(animation: AnimationDrawable): Int {
        var total = 0
        for (i in 0 until animation.numberOfFrames) {
            total += animation.getDuration(i)
        }
        return total
    }

    fun decodeGifAnimation(context: Context): AnimationDrawable? {
        val bytes = context.resources.openRawResource(R.raw.brand_lockup_anim).use { it.readBytes() }
        return decodeGifBytes(context, bytes)
    }

    fun decodeGifBytes(context: Context, bytes: ByteArray): AnimationDrawable? {
        if (Build.VERSION.SDK_INT >= 28) {
            // Prefer Movie for a deterministic non-looping frame sequence that
            // ends before we swap to the static lockup PNG.
        }
        val movie = Movie.decodeStream(ByteArrayInputStream(bytes)) ?: return null
        if (movie.duration() <= 0 || movie.width() <= 0 || movie.height() <= 0) {
            return null
        }
        val animation = AnimationDrawable()
        animation.isOneShot = true
        val frameCount = estimateFrameCount(movie)
        val frameDuration = (movie.duration() / frameCount).coerceAtLeast(1)
        val bitmap = Bitmap.createBitmap(movie.width(), movie.height(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        for (i in 0 until frameCount) {
            val time = (i * frameDuration).coerceAtMost(movie.duration() - 1)
            movie.setTime(time)
            canvas.drawColor(android.graphics.Color.TRANSPARENT, android.graphics.PorterDuff.Mode.CLEAR)
            movie.draw(canvas, 0f, 0f)
            val frame = bitmap.copy(Bitmap.Config.ARGB_8888, false)
            animation.addFrame(BitmapDrawable(context.resources, frame), frameDuration)
        }
        return animation
    }

    private fun estimateFrameCount(movie: Movie): Int {
        // Delivered GIF is 100 frames / 2500 ms. Prefer that cadence.
        val duration = movie.duration().coerceAtLeast(1)
        val guessed = (duration / 25).coerceIn(1, 120)
        return if (duration in 2450..2550) 100 else guessed
    }
}
