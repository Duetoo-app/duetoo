package com.dutoo.dutoo.castapp

import android.view.Surface

/**
 * Encoder seams for reverse cast (Spec 024 §5). Fakes in tests; production
 * uses [ScreenEncoder] via [DefaultEncoderFactory].
 */
interface EncoderSession {
    /** Surface the VirtualDisplay must render into (MediaCodec surface input). */
    val inputSurface: Surface?

    fun requestSyncFrame()

    fun setBitrateBps(bitrateBps: Int)

    fun release()
}

fun interface EncoderFactory {
    fun create(config: EncoderConfig): EncoderSession?
}

data class EncoderConfig(
    val mime: String,
    val width: Int,
    val height: Int,
    val fps: Int,
    val bitrateBps: Int,
    val hardwarePreferred: Boolean = true
)

/** Access-unit callback from the encoder (Annex-B by convention). */
fun interface EncodedFrameListener {
    fun onAccessUnit(bytes: ByteArray, isKeyFrame: Boolean, ptsUs: Long)
}

class DefaultEncoderFactory(
    private val listener: EncodedFrameListener? = null
) : EncoderFactory {
    override fun create(config: EncoderConfig): EncoderSession? {
        return ScreenEncoder.create(config, listener)
    }
}
