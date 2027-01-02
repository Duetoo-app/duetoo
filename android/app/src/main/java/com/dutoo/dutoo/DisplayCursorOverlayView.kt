@file:Suppress("MagicNumber")

package com.dutoo.dutoo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.util.Log
import android.view.View
import android.widget.FrameLayout
import com.dutoo.dutoo.protocol.CursorPlaneProtocol
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetSocketAddress
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Spec 061 / 062 — Zero-lag GPU-accelerated hardware cursor overlay for Extend & Mirror Display.
 *
 * Renders the exact live macOS system cursor bitmap (validated <= 128x128 with clamped hotspot,
 * recycling replaced bitmaps) with a crisp white-fill fallback arrow. Moved purely via GPU
 * `translationX` / `translationY` (< 0.05ms, 120Hz).
 */
class DisplayCursorOverlayView(context: Context) : View(context) {
    private val density = context.resources.displayMetrics.density
    private var shape = CursorPlaneProtocol.Shape.ARROW
    private var customBitmap: Bitmap? = null
    private var customHotX = 2f * density
    private var customHotY = 2f * density
    private val customSizePx = (30f * density).toInt().coerceAtLeast(30)
    private val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val dstRect = RectF()

    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.FILL
    }
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.BLACK
        style = Paint.Style.STROKE
        strokeWidth = 1.6f * density
        strokeJoin = Paint.Join.ROUND
        strokeCap = Paint.Cap.ROUND
    }
    private val arrowPath = Path()

    init {
        visibility = GONE
        isClickable = false
        isFocusable = false
        layoutParams = FrameLayout.LayoutParams(customSizePx, customSizePx)
        buildArrowPath()
    }

    private fun buildArrowPath() {
        val s = density
        arrowPath.reset()
        arrowPath.moveTo(2f * s, 2f * s)
        arrowPath.lineTo(2f * s, 20f * s)
        arrowPath.lineTo(6.6f * s, 15.6f * s)
        arrowPath.lineTo(10.2f * s, 23f * s)
        arrowPath.lineTo(13f * s, 21.6f * s)
        arrowPath.lineTo(9.4f * s, 14.2f * s)
        arrowPath.lineTo(15.2f * s, 14.2f * s)
        arrowPath.close()
    }

    fun updateCursorBitmap(bitmap: Bitmap, hotXRatio: Float, hotYRatio: Float) {
        val previous = customBitmap
        customBitmap = bitmap
        customHotX = hotXRatio.coerceIn(0f, 1f) * customSizePx
        customHotY = hotYRatio.coerceIn(0f, 1f) * customSizePx
        invalidate()
        if (previous != null && previous !== bitmap && !previous.isRecycled) {
            previous.recycle()
        }
    }

    fun applyCursor(
        pkt: CursorPlaneProtocol.Packet,
        surfaceWidth: Int,
        surfaceHeight: Int
    ) {
        if (!pkt.visible || surfaceWidth <= 0 || surfaceHeight <= 0) {
            if (visibility != GONE) visibility = GONE
            return
        }
        if (visibility != VISIBLE) visibility = VISIBLE
        if (shape != pkt.shape) {
            shape = pkt.shape
            invalidate()
        }
        val hotX = if (customBitmap != null) {
            customHotX
        } else if (pkt.shape == CursorPlaneProtocol.Shape.I_BEAM) {
            10f * density
        } else {
            2f * density
        }
        val hotY = if (customBitmap != null) {
            customHotY
        } else if (pkt.shape == CursorPlaneProtocol.Shape.I_BEAM) {
            12f * density
        } else {
            2f * density
        }
        translationX = (pkt.normX * surfaceWidth) - hotX
        translationY = (pkt.normY * surfaceHeight) - hotY
    }

    override fun onDraw(canvas: Canvas) {
        val bmp = customBitmap
        if (bmp != null && !bmp.isRecycled) {
            dstRect.set(0f, 0f, width.toFloat(), height.toFloat())
            canvas.drawBitmap(bmp, null, dstRect, bitmapPaint)
            return
        }
        when (shape) {
            CursorPlaneProtocol.Shape.I_BEAM -> {
                val cx = 10f * density
                val top = 3f * density
                val bottom = 21f * density
                val cap = 3.5f * density
                canvas.drawLine(cx, top, cx, bottom, strokePaint)
                canvas.drawLine(cx - cap, top, cx + cap, top, strokePaint)
                canvas.drawLine(cx - cap, bottom, cx + cap, bottom, strokePaint)
                canvas.drawLine(cx, top, cx, bottom, fillPaint.apply { strokeWidth = 1.2f * density })
            }
            else -> {
                canvas.drawPath(arrowPath, fillPaint)
                canvas.drawPath(arrowPath, strokePaint)
            }
        }
    }
}

/**
 * Lightweight UDP receiver on port 45890 for `duetoo-cursor/v1` ("DTCR") & live OS cursor
 * bitmaps ("DTCI"), with sessionTag reset (fixes Extend <-> Mirror switching), 2-second
 * "DTCA" heartbeat, strict sender IP pinning, and OOM-safe PNG bounds validation.
 */
class CursorPlaneReceiver(
    private val expectedHostIp: String? = null,
    private val onPacket: (CursorPlaneProtocol.Packet) -> Unit,
    private val onCursorBitmap: (Bitmap, Float, Float) -> Unit = { _, _, _ -> }
) {
    private val running = AtomicBoolean(false)
    private var socket: DatagramSocket? = null
    private var thread: Thread? = null

    fun start() {
        if (!running.compareAndSet(false, true)) return
        thread = Thread({ runReceiveLoop() }, "duetoo-cursor-udp").apply {
            isDaemon = true
            start()
        }
    }

    private fun runReceiveLoop() {
        val sock = runCatching {
            DatagramSocket(null).apply {
                reuseAddress = true
                broadcast = true
                bind(InetSocketAddress(CursorPlaneProtocol.DEFAULT_UDP_PORT))
            }
        }.getOrNull()
        if (sock == null) {
            running.set(false)
            return
        }
        socket = sock
        val buf = ByteArray(MAX_UDP_BUF)
        val pinnedIp = expectedHostIp
            ?.trim()
            ?.takeIf { it.isNotEmpty() && it != "127.0.0.1" && !it.equals("localhost", ignoreCase = true) }
        val state = ReceiveState(lockedSenderIp = pinnedIp)

        while (running.get()) {
            val dgram = DatagramPacket(buf, buf.size)
            try {
                sock.receive(dgram)
                processDatagram(sock, dgram, buf, state)
            } catch (_: Exception) {
                if (!running.get()) break
            }
        }
    }

    private fun processDatagram(
        sock: DatagramSocket,
        dgram: DatagramPacket,
        buf: ByteArray,
        state: ReceiveState
    ) {
        val len = dgram.length
        val senderIp = dgram.address?.hostAddress.orEmpty()

        // Spec 062: Reject DTCI bitmaps until sender IP is locked (and only from lockedSenderIp).
        if (isBitmapPacket(buf, len)) {
            if (state.lockedSenderIp != null && state.lockedSenderIp == senderIp) {
                handleBitmapPacket(buf, len)
            }
            return
        }

        val pkt = CursorPlaneProtocol.decode(dgram.data, len) ?: return

        // Spec 062 anti-hijack: never let a different LAN host steal lockedSenderIp via a new sessionTag.
        if (state.lockedSenderIp != null && state.lockedSenderIp != senderIp) {
            return
        }
        if (state.lockedSenderIp == null) {
            state.lockedSenderIp = senderIp
        }
        if (pkt.sessionTag != state.currentSessionTag) {
            state.currentSessionTag = pkt.sessionTag
            state.lastSeq = -1L
            state.lastAckSentNs = 0L
        }

        val nowNs = System.nanoTime()
        if (nowNs - state.lastAckSentNs >= ACK_HEARTBEAT_NS) {
            state.lastAckSentNs = nowNs
            runCatching {
                sock.send(DatagramPacket(ACK_BYTES, ACK_BYTES.size, dgram.address, dgram.port))
            }
        }

        if (state.lastSeq >= 0L) {
            if (!CursorPlaneProtocol.isNewer(pkt.seq, state.lastSeq)) {
                state.outOfOrder += 1
                return
            }
            val gap = ((pkt.seq.toInt() - state.lastSeq.toInt()) - 1).coerceAtLeast(0)
            state.seqGaps += gap
        }
        state.lastSeq = pkt.seq
        state.recordTimingAndMaybeLog(nowNs)
        onPacket(pkt)
    }

    private fun isBitmapPacket(buf: ByteArray, len: Int): Boolean =
        len >= BITMAP_HEADER_SIZE &&
            buf[0] == 0x44.toByte() && buf[1] == 0x54.toByte() &&
            buf[2] == 0x43.toByte() && buf[3] == 0x49.toByte()

    private fun handleBitmapPacket(buf: ByteArray, len: Int) {
        val hotX = buf[5].toInt() and 0xFF
        val hotY = buf[6].toInt() and 0xFF
        val sizePx = (buf[7].toInt() and 0xFF).coerceAtLeast(1)
        val pngLen = ((buf[8].toInt() and 0xFF) shl 8) or (buf[9].toInt() and 0xFF)
        if (pngLen <= 0 || BITMAP_HEADER_SIZE + pngLen > len) return

        // Spec 062 OOM defense: validate PNG dimensions before allocating pixel buffer.
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(buf, BITMAP_HEADER_SIZE, pngLen, boundsOpts)
        val validWidth = boundsOpts.outWidth in 1..MAX_CURSOR_DIM_PX
        val validHeight = boundsOpts.outHeight in 1..MAX_CURSOR_DIM_PX
        if (!validWidth || !validHeight) return
        val bmp = BitmapFactory.decodeByteArray(buf, BITMAP_HEADER_SIZE, pngLen) ?: return
        onCursorBitmap(
            bmp,
            (hotX.toFloat() / sizePx).coerceIn(0f, 1f),
            (hotY.toFloat() / sizePx).coerceIn(0f, 1f)
        )
    }

    fun stop() {
        running.set(false)
        runCatching { socket?.close() }
        socket = null
        thread?.interrupt()
        thread = null
    }

    private class ReceiveState(
        var lockedSenderIp: String? = null
    ) {
        var currentSessionTag: Int = -1
        var lastSeq: Long = -1L
        var lastAckSentNs: Long = 0L
        var windowStartNs: Long = System.nanoTime()
        var lastPktNs: Long = 0L
        var rxCount: Int = 0
        var seqGaps: Int = 0
        var outOfOrder: Int = 0
        val deltasMs = ArrayList<Double>(256)

        fun recordTimingAndMaybeLog(nowNs: Long) {
            if (lastPktNs > 0L) {
                deltasMs.add((nowNs - lastPktNs) / NS_PER_MS)
            }
            lastPktNs = nowNs
            rxCount += 1
            if (nowNs - windowStartNs >= NS_PER_SEC && rxCount > 0) {
                deltasMs.sort()
                val p50 = deltasMs.getOrNull(deltasMs.size / 2) ?: 0.0
                val p95 = deltasMs.getOrNull((deltasMs.size * 95) / 100) ?: 0.0
                val maxMs = deltasMs.lastOrNull() ?: 0.0
                Log.i(
                    "DuetooPerf",
                    "CURSOR_PERF hz=$rxCount p50_ms=%.2f p95_ms=%.2f max_ms=%.2f seq_gaps=$seqGaps ooo=$outOfOrder"
                        .format(p50, p95, maxMs)
                )
                windowStartNs = nowNs
                rxCount = 0
                seqGaps = 0
                outOfOrder = 0
                deltasMs.clear()
            }
        }
    }

    companion object {
        private const val MAX_UDP_BUF = 2048
        private const val BITMAP_HEADER_SIZE = 10
        private const val MAX_CURSOR_DIM_PX = 128
        private const val ACK_HEARTBEAT_NS = 2_000_000_000L
        private const val NS_PER_MS = 1_000_000.0
        private const val NS_PER_SEC = 1_000_000_000L
        private val ACK_BYTES = byteArrayOf(0x44, 0x54, 0x43, 0x41) // "DTCA"
    }
}
