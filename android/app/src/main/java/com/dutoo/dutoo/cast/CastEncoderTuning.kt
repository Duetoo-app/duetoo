@file:Suppress("FunctionOnlyReturningConstant")

package com.dutoo.dutoo.cast

/**
 * Ordered MediaCodec configure attempts (Spec 024 §3.6.5 / FR-024-23).
 *
 * Pure: returns a ladder the adapter tries in turn. No MediaCodec types.
 */
object CastEncoderTuning {
    const val DEFAULT_FPS: Int = 30
    const val SOFTWARE_MAX_FPS: Int = 24
    const val SOFTWARE_LONG_EDGE: Int = 1280
    const val IDR_INTERVAL_SEC: Int = 2
    const val REPEAT_PREVIOUS_FRAME_MS: Int = 500
    const val IDR_RECREATE_TIMEOUT_MS: Long = 1_500L

    enum class ProfileRequest {
        HIGH,
        MAIN,
        BASELINE,
        NONE
    }

    enum class BitrateMode {
        CBR,
        VBR
    }

    data class Attempt(
        val rung: Int,
        val width: Int,
        val height: Int,
        val fps: Int,
        val bitrateBps: Int,
        val bitrateMode: BitrateMode,
        val profile: ProfileRequest,
        val hardwarePreferred: Boolean,
        val includeLatencyKeys: Boolean,
        val includeMaxBFrames: Boolean,
        val prependHeaderToSync: Boolean,
        val repeatPreviousFrameMs: Int,
        val softwareCapped: Boolean
    )

    data class VendorSkip(
        val encoderNameContains: String,
        val skipRungs: Set<Int>
    )

    data class Request(
        val width: Int,
        val height: Int,
        val fps: Int,
        val bitrateBps: Int,
        val apiLevel: Int,
        val alignment: Int = 16,
        val cbrSupported: Boolean = true,
        val vendorSkips: List<VendorSkip> = emptyList(),
        val encoderName: String = ""
    )

    fun ladder(request: Request): List<Attempt> {
        val skips = skipSet(request)
        val out = mutableListOf<Attempt>()
        fun add(attempt: Attempt) {
            if (attempt.rung !in skips) out.add(attempt)
        }

        val base = Attempt(
            rung = 1,
            width = request.width,
            height = request.height,
            fps = request.fps,
            bitrateBps = request.bitrateBps,
            bitrateMode = if (request.cbrSupported) {
                BitrateMode.CBR
            } else {
                BitrateMode.VBR
            },
            profile = ProfileRequest.HIGH,
            hardwarePreferred = true,
            includeLatencyKeys = request.apiLevel >= 30,
            includeMaxBFrames = request.apiLevel >= 29,
            prependHeaderToSync = request.apiLevel >= 29,
            repeatPreviousFrameMs = REPEAT_PREVIOUS_FRAME_MS,
            softwareCapped = false
        )
        add(base)
        add(
            base.copy(
                rung = 2,
                includeLatencyKeys = false,
                includeMaxBFrames = false
            )
        )
        add(base.copy(rung = 3, profile = ProfileRequest.NONE))
        add(
            base.copy(
                rung = 4,
                bitrateMode = BitrateMode.VBR,
                profile = ProfileRequest.NONE
            )
        )

        val smaller = shrinkSize(
            request.width,
            request.height,
            request.alignment
        )
        add(
            base.copy(
                rung = 5,
                width = smaller.first,
                height = smaller.second,
                profile = ProfileRequest.NONE,
                bitrateMode = BitrateMode.VBR,
                includeLatencyKeys = false,
                includeMaxBFrames = false
            )
        )

        val soft = softSize(request.width, request.height)
        add(
            Attempt(
                rung = 6,
                width = soft.first,
                height = soft.second,
                fps = minOf(request.fps, SOFTWARE_MAX_FPS),
                bitrateBps = request.bitrateBps,
                bitrateMode = BitrateMode.VBR,
                profile = ProfileRequest.NONE,
                hardwarePreferred = false,
                includeLatencyKeys = false,
                includeMaxBFrames = false,
                prependHeaderToSync = request.apiLevel >= 29,
                repeatPreviousFrameMs = REPEAT_PREVIOUS_FRAME_MS,
                softwareCapped = true
            )
        )
        return out
    }

    /** After the ladder is exhausted the adapter stops with encoder_failed. */
    fun exhausted(): Boolean = true

    private fun skipSet(request: Request): Set<Int> {
        if (request.encoderName.isEmpty()) return emptySet()
        val name = request.encoderName.lowercase()
        val skips = mutableSetOf<Int>()
        for (entry in request.vendorSkips) {
            if (name.contains(entry.encoderNameContains.lowercase())) {
                skips.addAll(entry.skipRungs)
            }
        }
        return skips
    }

    /** Next lower alignment step, then clamp long edge to 1280. */
    private fun shrinkSize(
        width: Int,
        height: Int,
        alignment: Int
    ): Pair<Int, Int> {
        var w = (width - alignment).coerceAtLeast(alignment)
        var h = (height - alignment).coerceAtLeast(alignment)
        val long = maxOf(w, h)
        if (long > SOFTWARE_LONG_EDGE) {
            val scale = SOFTWARE_LONG_EDGE.toDouble() / long.toDouble()
            w = CastEncodePlan.alignDown(
                floorScale(w, scale),
                alignment
            ).coerceAtLeast(alignment)
            h = CastEncodePlan.alignDown(
                floorScale(h, scale),
                alignment
            ).coerceAtLeast(alignment)
        }
        return w to h
    }

    private fun softSize(width: Int, height: Int): Pair<Int, Int> {
        val long = maxOf(width, height)
        if (long <= SOFTWARE_LONG_EDGE) return width to height
        val scale = SOFTWARE_LONG_EDGE.toDouble() / long.toDouble()
        val w = maxOf(2, floorScale(width, scale) / 2 * 2)
        val h = maxOf(2, floorScale(height, scale) / 2 * 2)
        return w to h
    }

    private fun floorScale(value: Int, scale: Double): Int =
        kotlin.math.floor(value * scale).toInt()
}
