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
 * Spec 061 — Zero-lag GPU-accelerated hardware cursor overlay for Extend & Mirror Display.
 *
 * Renders the exact live macOS system cursor bitmap (received via "DTCI" UDP packet, preserving
 * custom Accessibility white/colored cursor themes and all OS cursor shapes) with a crisp
 * white-fill fallback arrow. Moved purely via `translationX` / `translationY` (< 0.05ms, 120Hz).
 */
class DisplayCursorOverlayView(context: Context) : View(context) {
    private val density = context.resources.displayMetrics.density
    private var shape = CursorPlaneProtocol.Shape.ARROW
    private var customBitmap: Bitmap? = null
    private var customHotX = 2f * density
    private var customHotY = 2f * density
    private var customSizePx = (30f * density).toInt().coerceAtLeast(30)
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
        customBitmap = bitmap
        customHotX = hotXRatio * customSizePx
        customHotY = hotYRatio * customSizePx
        invalidate()
    }

    fun applyCursor(
        visible: Boolean,
        newShape: CursorPlaneProtocol.Shape,
        normX: Float,
        normY: Float,
        surfaceWidth: Int,
        surfaceHeight: Int
    ) {
        if (!visible || surfaceWidth <= 0 || surfaceHeight <= 0) {
            if (visibility != GONE) visibility = GONE
            return
        }
        if (visibility != VISIBLE) visibility = VISIBLE
        if (shape != newShape) {
            shape = newShape
            invalidate()
        }
        val hotX = if (customBitmap != null) {
            customHotX
        } else if (newShape == CursorPlaneProtocol.Shape.I_BEAM) {
            10f * density
        } else {
            2f * density
        }
        val hotY = if (customBitmap != null) {
            customHotY
        } else if (newShape == CursorPlaneProtocol.Shape.I_BEAM) {
            12f * density
        } else {
            2f * density
        }
        translationX = (normX * surfaceWidth) - hotX
        translationY = (normY * surfaceHeight) - hotY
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
 * bitmaps ("DTCI"), plus structured `DuetooPerf` 1-second telemetry for objective QA benchmarking.
 */
class CursorPlaneReceiver(
    private val onPacket: (CursorPlaneProtocol.Packet) -> Unit,
    private val onCursorBitmap: (Bitmap, Float, Float) -> Unit = { _, _, _ -> }
) {
    private val running = AtomicBoolean(false)
    private var socket: DatagramSocket? = null
    private var thread: Thread? = null
    private var lastSeq: Long = -1L
    private var ackSent = false

    fun start() {
        if (!running.compareAndSet(false, true)) return
        lastSeq = -1L
        ackSent = false
        thread = Thread({
            val sock = runCatching {
                DatagramSocket(null).apply {
                    reuseAddress = true
                    broadcast = true
                    bind(InetSocketAddress(CursorPlaneProtocol.DEFAULT_UDP_PORT))
                }
            }.getOrNull()
            if (sock == null) {
                running.set(false)
                return@Thread
            }
            socket = sock
            val buf = ByteArray(2048)
            val ackBytes = byteArrayOf(0x44, 0x54, 0x43, 0x41) // "DTCA"

            var windowStartNs = System.nanoTime()
            var lastPktNs = 0L
            var rxCount = 0
            var seqGaps = 0
            var outOfOrder = 0
            val deltasMs = ArrayList<Double>(256)

            while (running.get()) {
                val dgram = DatagramPacket(buf, buf.size)
                try {
                    sock.receive(dgram)
                    val len = dgram.length
                    if (len >= 10 &&
                        buf[0] == 0x44.toByte() && buf[1] == 0x54.toByte() &&
                        buf[2] == 0x43.toByte() && buf[3] == 0x49.toByte()
                    ) {
                        handleBitmapPacket(buf, len)
                        continue
                    }

                    val pkt = CursorPlaneProtocol.decode(dgram.data, len) ?: continue
                    if (!ackSent) {
                        ackSent = true
                        runCatching {
                            sock.send(DatagramPacket(ackBytes, ackBytes.size, dgram.address, dgram.port))
                        }
                    }
                    if (lastSeq >= 0) {
                        if (!CursorPlaneProtocol.isNewer(pkt.seq, lastSeq)) {
                            outOfOrder += 1
                            continue
                        }
                        val gap = (pkt.seq - lastSeq) - 1
                        if (gap > 0) seqGaps += gap.toInt()
                    }
                    lastSeq = pkt.seq

                    val nowNs = System.nanoTime()
                    if (lastPktNs > 0L) {
                        deltasMs.add((nowNs - lastPktNs) / 1_000_000.0)
                    }
                    lastPktNs = nowNs
                    rxCount += 1

                    if (nowNs - windowStartNs >= 1_000_000_000L && rxCount > 0) {
                        deltasMs.sort()
                        val p50 = if (deltasMs.isNotEmpty()) deltasMs[deltasMs.size / 2] else 0.0
                        val p95 = if (deltasMs.isNotEmpty()) deltasMs[(deltasMs.size * 95) / 100] else 0.0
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

                    onPacket(pkt)
                } catch (_: Exception) {
                    if (!running.get()) break
                }
            }
        }, "duetoo-cursor-udp").apply {
            isDaemon = true
            start()
        }
    }

    private fun handleBitmapPacket(buf: ByteArray, len: Int) {
        val hotX = buf[5].toInt() and 0xFF
        val hotY = buf[6].toInt() and 0xFF
        val sizePx = (buf[7].toInt() and 0xFF).coerceAtLeast(1)
        val pngLen = ((buf[8].toInt() and 0xFF) shl 8) or (buf[9].toInt() and 0xFF)
        if (pngLen <= 0 || 10 + pngLen > len) return
        val bmp = BitmapFactory.decodeByteArray(buf, 10, pngLen) ?: return
        onCursorBitmap(bmp, hotX.toFloat() / sizePx, hotY.toFloat() / sizePx)
    }

    fun stop() {
        running.set(false)
        runCatching { socket?.close() }
        socket = null
        thread?.interrupt()
        thread = null
    }
}
