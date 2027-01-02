package com.dutoo.dutoo

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Build
import android.view.Surface
import java.nio.ByteBuffer

class VideoDecoder(
    private val surface: Surface,
    private val mimeType: String = MediaFormat.MIMETYPE_VIDEO_AVC
) {

    private var decoder: MediaCodec? = null
    private var isConfigured = false
    private var awaitingKeyframe = false
    private var frameWidth = 0
    private var frameHeight = 0

    private val TIMEOUT_US = 10_000L
    private val realtimeOperatingRateFps = 120
    private val isHevc = mimeType == MediaFormat.MIMETYPE_VIDEO_HEVC
    private var perfWindowStartNs = System.nanoTime()
    private var perfRenderedFrames = 0
    private var perfDroppedFrames = 0
    private val perfDecodeMs = ArrayList<Double>(128)

    init {
        setupDecoder()
    }

    private fun setupDecoder() {
        try {
            decoder = MediaCodec.createDecoderByType(mimeType)
        } catch (e: Exception) {
            throw RuntimeException("Failed to create decoder: ${e.message}", e)
        }
    }

    /** Sizes from the Mac's CONFIG. Call this before the first frame. */
    fun prepare(width: Int, height: Int) {
        frameWidth = width
        frameHeight = height
    }

    fun decode(data: ByteArray) {
        try {
            val isKeyframe = containsParameterSet(data)
            if (!isConfigured && isKeyframe) {
                configureDecoder(data)
            }

            if (!isConfigured) {
                return
            }

            if (awaitingKeyframe) {
                if (!isKeyframe) return
                awaitingKeyframe = false
            }

            val codec = decoder ?: return
            drainOutput(codec)

            var inputBufferIndex = codec.dequeueInputBuffer(TIMEOUT_US)
            if (inputBufferIndex < 0) {
                drainOutput(codec)
                inputBufferIndex = codec.dequeueInputBuffer(TIMEOUT_US)
            }
            if (inputBufferIndex < 0) {
                // Dropping a P-frame breaks HEVC/AVC reference chains until the next IDR.
                awaitingKeyframe = true
                return
            }

            val inputBuffer = codec.getInputBuffer(inputBufferIndex)
            inputBuffer?.clear()
            inputBuffer?.put(data)

            val decodeStartNs = System.nanoTime()
            codec.queueInputBuffer(
                inputBufferIndex,
                0,
                data.size,
                System.nanoTime() / 1000,
                0
            )

            drainOutput(codec, decodeStartNs)
        } catch (e: Exception) {
            android.util.Log.e("Duetoo", "decode failed", e)
        }
    }

    private fun drainOutput(codec: MediaCodec, decodeStartNs: Long = 0L) {
        val bufferInfo = MediaCodec.BufferInfo()
        var latestIndex = -1
        var outputBufferIndex = codec.dequeueOutputBuffer(bufferInfo, 0)
        while (outputBufferIndex >= 0) {
            if (latestIndex >= 0) {
                // Spec 061 Zero-Queue: drop superseded frames without rendering so lag never accumulates.
                codec.releaseOutputBuffer(latestIndex, false)
                perfDroppedFrames += 1
            }
            latestIndex = outputBufferIndex
            outputBufferIndex = codec.dequeueOutputBuffer(bufferInfo, 0)
        }
        if (latestIndex >= 0) {
            codec.releaseOutputBuffer(latestIndex, true)
            perfRenderedFrames += 1
            val nowNs = System.nanoTime()
            if (decodeStartNs > 0L) {
                perfDecodeMs.add((nowNs - decodeStartNs) / 1_000_000.0)
            }
            if (nowNs - perfWindowStartNs >= 1_000_000_000L && perfRenderedFrames > 0) {
                perfDecodeMs.sort()
                val p50 = if (perfDecodeMs.isNotEmpty()) perfDecodeMs[perfDecodeMs.size / 2] else 0.0
                val p95 = if (perfDecodeMs.isNotEmpty()) perfDecodeMs[(perfDecodeMs.size * 95) / 100] else 0.0
                android.util.Log.i(
                    "DuetooPerf",
                    "VIDEO_PERF fps=$perfRenderedFrames dropped=$perfDroppedFrames decode_p50_ms=%.2f decode_p95_ms=%.2f"
                        .format(p50, p95)
                )
                perfWindowStartNs = nowNs
                perfRenderedFrames = 0
                perfDroppedFrames = 0
                perfDecodeMs.clear()
            }
        }
    }

    private fun containsParameterSet(data: ByteArray): Boolean {
        var found = false
        AnnexBNals.forEachNal(data) { _, avcType, hevcType ->
            found = if (isHevc) {
                hevcType == 32 || hevcType == 33
            } else {
                avcType == 7
            }
            !found
        }
        return found
    }

    private fun configureDecoder(data: ByteArray) {
        if (frameWidth <= 0 || frameHeight <= 0) return
        val wantLowLatency = DecoderTuning.lowLatency(
            Build.VERSION.SDK_INT,
            supportsLowLatency()
        )
        try {
            startCodec(data, wantLowLatency)
        } catch (first: Exception) {
            if (!wantLowLatency) throw first
            android.util.Log.w("Duetoo", "low-latency configure failed, retrying", first)
            rebuildCodec()
            startCodec(data, false)
        }
    }

    private fun supportsLowLatency(): Boolean {
        if (Build.VERSION.SDK_INT < 30) return false
        val codec = decoder ?: return false
        return try {
            codec.codecInfo
                .getCapabilitiesForType(mimeType)
                .isFeatureSupported(MediaCodecInfo.CodecCapabilities.FEATURE_LowLatency)
        } catch (_: Exception) {
            false
        }
    }

    private fun rebuildCodec() {
        try {
            decoder?.release()
        } catch (_: Exception) {
        }
        decoder = MediaCodec.createDecoderByType(mimeType)
        isConfigured = false
    }

    private fun startCodec(data: ByteArray, lowLatency: Boolean) {
        val format = MediaFormat.createVideoFormat(
            mimeType,
            frameWidth,
            frameHeight
        )

        // Omit KEY_COLOR_FORMAT when decoding directly to a Surface so hardware
        // decoders (e.g. Huawei Kirin OMX) use zero-copy ANW buffers instead of
        // falling back to a software renderer.
        if (lowLatency) {
            format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
            format.setInteger(MediaFormat.KEY_PRIORITY, 0)
            format.setInteger(MediaFormat.KEY_OPERATING_RATE, realtimeOperatingRateFps)
        }

        if (isHevc) {
            val (vps, sps, pps) = extractHevcParameterSets(data)
            if (vps != null && sps != null) {
                format.setByteBuffer("csd-0", ByteBuffer.wrap(vps + sps + (pps ?: ByteArray(0))))
            }
        } else {
            val (sps, pps) = extractSPSAndPPS(data)
            if (sps != null) {
                format.setByteBuffer("csd-0", ByteBuffer.wrap(sps))
            }
            if (pps != null) {
                format.setByteBuffer("csd-1", ByteBuffer.wrap(pps))
            }
        }

        decoder?.configure(format, surface, null, 0)
        decoder?.start()

        isConfigured = true
    }

    private fun extractSPSAndPPS(data: ByteArray): Pair<ByteArray?, ByteArray?> {
        var sps: ByteArray? = null
        var pps: ByteArray? = null
        AnnexBNals.forEachNal(data) { nal, avcType, _ ->
            when (avcType) {
                7 -> sps = nal
                8 -> pps = nal
            }
            true
        }
        return Pair(sps, pps)
    }

    private fun extractHevcParameterSets(
        data: ByteArray
    ): Triple<ByteArray?, ByteArray?, ByteArray?> {
        var vps: ByteArray? = null
        var sps: ByteArray? = null
        var pps: ByteArray? = null
        AnnexBNals.forEachNalWithStartCode(data) { nalWithStart, hevcType ->
            when (hevcType) {
                32 -> vps = nalWithStart
                33 -> sps = nalWithStart
                34 -> pps = nalWithStart
            }
            true
        }
        return Triple(vps, sps, pps)
    }

    fun release() {
        try {
            decoder?.stop()
            decoder?.release()
        } catch (_: Exception) {
        }
        decoder = null
    }
}
