package com.dutoo.dutoo

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Build
import android.view.Surface
import java.nio.ByteBuffer

class VideoDecoder(private val surface: Surface) {
    
    private var decoder: MediaCodec? = null
    private var isConfigured = false
    private var frameWidth = 0
    private var frameHeight = 0
    
    private val TIMEOUT_US = 10_000L
    
    init {
        setupDecoder()
    }
    
    private fun setupDecoder() {
        try {
            // Create H.264 decoder
            decoder = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            
            // We'll configure it when we receive the first SPS/PPS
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
            // Look for SPS/PPS in the data to configure decoder
            if (!isConfigured && containsSPS(data)) {
                configureDecoder(data)
            }
            
            if (!isConfigured) {
                return // Wait for SPS/PPS
            }
            
            // Feed data to decoder
            val inputBufferIndex = decoder!!.dequeueInputBuffer(TIMEOUT_US)
            if (inputBufferIndex >= 0) {
                val inputBuffer = decoder!!.getInputBuffer(inputBufferIndex)
                inputBuffer?.clear()
                inputBuffer?.put(data)
                
                decoder!!.queueInputBuffer(
                    inputBufferIndex,
                    0,
                    data.size,
                    System.nanoTime() / 1000,
                    0
                )
            }
            
            // Get decoded frame
            val bufferInfo = MediaCodec.BufferInfo()
            var outputBufferIndex = decoder!!.dequeueOutputBuffer(bufferInfo, 0)
            
            while (outputBufferIndex >= 0) {
                // Render to surface
                decoder!!.releaseOutputBuffer(outputBufferIndex, true)
                
                outputBufferIndex = decoder!!.dequeueOutputBuffer(bufferInfo, 0)
            }
            
            if (outputBufferIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val format = decoder!!.outputFormat
                // Format changed
            }
            
        } catch (e: Exception) {
            android.util.Log.e("Duetoo", "decode failed", e)
        }
    }
    
    private fun containsSPS(data: ByteArray): Boolean {
        // Look for SPS NAL unit (type 7)
        for (i in 0 until data.size - 4) {
            if (data[i] == 0.toByte() && 
                data[i + 1] == 0.toByte() && 
                data[i + 2] == 0.toByte() && 
                data[i + 3] == 1.toByte() &&
                i + 4 < data.size) {
                val nalType = (data[i + 4].toInt() and 0x1F)
                if (nalType == 7) { // SPS
                    return true
                }
            }
        }
        return false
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
                .getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC)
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
        decoder = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        isConfigured = false
    }

    private fun startCodec(data: ByteArray, lowLatency: Boolean) {
        val format = MediaFormat.createVideoFormat(
            MediaFormat.MIMETYPE_VIDEO_AVC,
            frameWidth,
            frameHeight
        )
        
        format.setInteger(
            MediaFormat.KEY_COLOR_FORMAT,
            MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible
        )
        if (lowLatency) {
            format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
        }
        
        // Extract SPS and PPS from data
        val (sps, pps) = extractSPSAndPPS(data)
        
        if (sps != null) {
            format.setByteBuffer("csd-0", ByteBuffer.wrap(sps))
        }
        if (pps != null) {
            format.setByteBuffer("csd-1", ByteBuffer.wrap(pps))
        }
        
        decoder?.configure(format, surface, null, 0)
        decoder?.start()
        
        isConfigured = true
    }
    
    private fun extractSPSAndPPS(data: ByteArray): Pair<ByteArray?, ByteArray?> {
        var sps: ByteArray? = null
        var pps: ByteArray? = null
        
        var i = 0
        while (i < data.size - 4) {
            if (data[i] == 0.toByte() && 
                data[i + 1] == 0.toByte() && 
                data[i + 2] == 0.toByte() && 
                data[i + 3] == 1.toByte()) {
                
                // Find next start code
                var nextStart = i + 4
                while (nextStart < data.size - 3) {
                    if (data[nextStart] == 0.toByte() && 
                        data[nextStart + 1] == 0.toByte() && 
                        data[nextStart + 2] == 0.toByte() && 
                        data[nextStart + 3] == 1.toByte()) {
                        break
                    }
                    nextStart++
                }
                
                val nalUnit = data.copyOfRange(i + 4, nextStart)
                val nalType = (nalUnit[0].toInt() and 0x1F)
                
                when (nalType) {
                    7 -> sps = nalUnit // SPS
                    8 -> pps = nalUnit // PPS
                }
                
                i = nextStart
            } else {
                i++
            }
        }
        
        return Pair(sps, pps)
    }
    
    fun release() {
        try {
            decoder?.stop()
            decoder?.release()
        } catch (e: Exception) {
            // Ignore release errors
        }
        decoder = null
    }
}
