@file:Suppress("LongParameterList")

package com.dutoo.dutoo.cast

import kotlin.math.floor
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Pure encode-size plan (Spec 024 §3.6.5 / FR-024-21).
 *
 * Scales the capture size to fit the pixel cap while preserving aspect,
 * then rounds each edge **down** to the encoder alignment.
 */
object CastEncodePlan {
    const val DEFAULT_PIXEL_CAP: Long = 2_073_600L

    data class Size(val width: Int, val height: Int) {
        val pixels: Long get() = width.toLong() * height.toLong()
    }

    data class Plan(
        val size: Size,
        val scale: Double,
        val alignment: Int
    )

    fun plan(
        screenWidth: Int,
        screenHeight: Int,
        macMaxPixels: Long,
        phoneMaxPixels: Long,
        alignment: Int,
        absoluteCap: Long = DEFAULT_PIXEL_CAP
    ): Plan {
        require(screenWidth > 0 && screenHeight > 0)
        require(alignment > 0)
        val cap = min(min(macMaxPixels, phoneMaxPixels), absoluteCap)
            .coerceAtLeast(1L)
        val area = screenWidth.toLong() * screenHeight.toLong()
        val scale = if (area <= cap) {
            1.0
        } else {
            sqrt(cap.toDouble() / area.toDouble())
        }
        var width = alignDown(
            floor(screenWidth * scale).toInt(),
            alignment
        )
        var height = alignDown(
            floor(screenHeight * scale).toInt(),
            alignment
        )
        width = width.coerceAtLeast(alignment)
        height = height.coerceAtLeast(alignment)
        while (width.toLong() * height.toLong() > cap) {
            if (width >= height && width > alignment) {
                width -= alignment
            } else if (height > alignment) {
                height -= alignment
            } else {
                break
            }
        }
        return Plan(Size(width, height), scale, alignment)
    }

    /** Rescale Mac target bitrate by encode/request pixel ratio. */
    fun rescaleTargetBps(
        macTargetBps: Int,
        requestPixels: Long,
        encodePixels: Long
    ): Int {
        if (requestPixels <= 0L || encodePixels <= 0L) {
            return macTargetBps
        }
        if (encodePixels >= requestPixels) return macTargetBps
        val scaled = macTargetBps.toLong() * encodePixels / requestPixels
        return scaled.toInt().coerceAtLeast(1)
    }

    fun alignDown(value: Int, alignment: Int): Int {
        if (alignment <= 1) return value.coerceAtLeast(0)
        return (value / alignment) * alignment
    }
}
