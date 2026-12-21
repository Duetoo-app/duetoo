@file:Suppress("NestedBlockDepth", "LoopWithTooManyJumpStatements", "TooGenericExceptionCaught")

package com.dutoo.dutoo.castapp

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.Surface
import java.util.concurrent.atomic.AtomicBoolean

/**
 * MediaCodec surface-input encoder for reverse cast (Spec 024 §3.6.5).
 *
 * Thin adapter: configure + start, expose [inputSurface], request IDR / bitrate,
 * release. Full ladder retries live in [com.dutoo.dutoo.cast.CastEncoderTuning]
 * and a later wiring slice.
 */
class ScreenEncoder private constructor(
    private val codec: MediaCodec,
    override val inputSurface: Surface,
    private val listener: EncodedFrameListener?
) : EncoderSession {
    private val released = AtomicBoolean(false)
    private var cachedCsd: ByteArray? = null
    private var outCount = 0
    private val drainThread = Thread(::drainLoop, "cast-encoder-drain").also {
        it.isDaemon = true
        it.start()
    }

    override fun requestSyncFrame() {
        if (released.get()) return
        val params = Bundle()
        params.putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0)
        try {
            codec.setParameters(params)
        } catch (e: IllegalStateException) {
            Log.w(TAG, "requestSyncFrame failed", e)
        }
    }

    override fun setBitrateBps(bitrateBps: Int) {
        if (released.get() || bitrateBps <= 0) return
        val params = Bundle()
        params.putInt(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, bitrateBps)
        try {
            codec.setParameters(params)
        } catch (e: IllegalStateException) {
            Log.w(TAG, "setBitrate failed", e)
        }
    }

    override fun release() {
        if (!released.compareAndSet(false, true)) return
        try {
            codec.signalEndOfInputStream()
        } catch (_: Exception) {
            // Ignore — already stopped or never started feeding.
        }
        try {
            drainThread.join(500)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        try {
            codec.stop()
        } catch (_: Exception) {
            // Ignore.
        }
        try {
            codec.release()
        } catch (_: Exception) {
            // Ignore.
        }
        try {
            inputSurface.release()
        } catch (_: Exception) {
            // Ignore.
        }
    }

    private fun drainLoop() {
        val info = MediaCodec.BufferInfo()
        while (!released.get()) {
            val index = try {
                codec.dequeueOutputBuffer(info, 10_000)
            } catch (_: IllegalStateException) {
                break
            }
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> continue
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> continue
                index == MediaCodec.INFO_OUTPUT_BUFFERS_CHANGED -> continue
                index >= 0 -> {
                    try {
                        if (info.size > 0 && listener != null) {
                            val buffer = codec.getOutputBuffer(index)
                            if (buffer != null) {
                                val bytes = ByteArray(info.size)
                                buffer.position(info.offset)
                                buffer.limit(info.offset + info.size)
                                buffer.get(bytes)
                                val isCodecConfig =
                                    info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                                outCount += 1
                                if (outCount <= 5) {
                                    Log.i(
                                        TAG,
                                        "out #$outCount size=${info.size} flags=${info.flags} csd=$isCodecConfig"
                                    )
                                }
                                if (isCodecConfig) {
                                    cachedCsd = bytes
                                } else {
                                    val key = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
                                    val payload = if (key) prependCsdIfNeeded(bytes) else bytes
                                    listener.onAccessUnit(payload, key, info.presentationTimeUs)
                                }
                            }
                        }
                    } finally {
                        try {
                            codec.releaseOutputBuffer(index, false)
                        } catch (_: IllegalStateException) {
                            break
                        }
                    }
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        }
    }

    private fun prependCsdIfNeeded(frame: ByteArray): ByteArray {
        val csd = cachedCsd ?: return frame
        if (frame.size >= csd.size) {
            var matches = true
            for (i in csd.indices) {
                if (frame[i] != csd[i]) {
                    matches = false
                    break
                }
            }
            if (matches) return frame
        }
        val combined = ByteArray(csd.size + frame.size)
        System.arraycopy(csd, 0, combined, 0, csd.size)
        System.arraycopy(frame, 0, combined, csd.size, frame.size)
        return combined
    }

    companion object {
        private const val TAG = "ScreenEncoder"

        fun create(
            config: EncoderConfig,
            listener: EncodedFrameListener? = null
        ): ScreenEncoder? {
            val width = (config.width / 16) * 16
            val height = (config.height / 16) * 16
            val safeWidth = if (width >= 16) width else config.width
            val safeHeight = if (height >= 16) height else config.height
            return configureCodec(config, safeWidth, safeHeight, includeOptionalKeys = true, listener = listener)
                ?: configureCodec(config, safeWidth, safeHeight, includeOptionalKeys = false, listener = listener)
        }

        private fun configureCodec(
            config: EncoderConfig,
            width: Int,
            height: Int,
            includeOptionalKeys: Boolean,
            listener: EncodedFrameListener?
        ): ScreenEncoder? {
            val format = MediaFormat.createVideoFormat(
                config.mime,
                width,
                height
            ).apply {
                setInteger(
                    MediaFormat.KEY_COLOR_FORMAT,
                    MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
                )
                setInteger(MediaFormat.KEY_BIT_RATE, config.bitrateBps.coerceAtLeast(1))
                setInteger(MediaFormat.KEY_FRAME_RATE, config.fps.coerceAtLeast(1))
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
                if (includeOptionalKeys && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    setInteger(MediaFormat.KEY_PREPEND_HEADER_TO_SYNC_FRAMES, 1)
                    setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 500_000L)
                }
            }
            var codec: MediaCodec? = null
            return try {
                codec = MediaCodec.createEncoderByType(config.mime)
                codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                val surface = codec.createInputSurface()
                codec.start()
                ScreenEncoder(codec, surface, listener)
            } catch (e: Exception) {
                try {
                    codec?.release()
                } catch (_: Exception) {
                }
                Log.w(
                    TAG,
                    "encoder create failed (opt=$includeOptionalKeys): ${config.mime} ${width}x$height",
                    e
                )
                null
            }
        }
    }
}
