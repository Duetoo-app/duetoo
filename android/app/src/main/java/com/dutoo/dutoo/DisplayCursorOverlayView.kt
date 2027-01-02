@file:Suppress("MagicNumber")

package com.dutoo.dutoo

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.view.View
import android.widget.FrameLayout
import com.dutoo.dutoo.protocol.CursorPlaneProtocol
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetSocketAddress
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Spec 061 — Zero-lag GPU-accelerated hardware cursor overlay for Extend & Mirror Display.
 * Renders a crisp macOS-style vector cursor moved purely via `translationX` / `translationY`
 * on the RenderThread (< 0.05ms, 120Hz) — completely decoupled from video decode latency.
 */
class DisplayCursorOverlayView(context: Context) : View(context) {
    private val density = context.resources.displayMetrics.density
    private var shape = CursorPlaneProtocol.Shape.ARROW

    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.BLACK
        style = Paint.Style.FILL
    }
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = 1.8f * density
        strokeJoin = Paint.Join.ROUND
        strokeCap = Paint.Cap.ROUND
    }
    private val arrowPath = Path()

    init {
        visibility = GONE
        isClickable = false
        isFocusable = false
        val sizePx = (28f * density).toInt().coerceAtLeast(28)
        layoutParams = FrameLayout.LayoutParams(sizePx, sizePx)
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
        val hotspotOffsetX = if (newShape == CursorPlaneProtocol.Shape.I_BEAM) 10f * density else 2f * density
        val hotspotOffsetY = if (newShape == CursorPlaneProtocol.Shape.I_BEAM) 12f * density else 2f * density
        translationX = (normX * surfaceWidth) - hotspotOffsetX
        translationY = (normY * surfaceHeight) - hotspotOffsetY
    }

    override fun onDraw(canvas: Canvas) {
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
                canvas.drawPath(arrowPath, strokePaint)
                canvas.drawPath(arrowPath, fillPaint)
            }
        }
    }
}

/**
 * Lightweight UDP receiver on port 45890 for `duetoo-cursor/v1` packets.
 * Sends a 4-byte "DTCA" ack back to the Desktop host on first packet so Desktop
 * can safely hide the baked-in video cursor (`showsCursor = false`).
 */
class CursorPlaneReceiver(
    private val onPacket: (CursorPlaneProtocol.Packet) -> Unit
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
            val buf = ByteArray(64)
            val ackBytes = byteArrayOf(0x44, 0x54, 0x43, 0x41) // "DTCA"
            while (running.get()) {
                val dgram = DatagramPacket(buf, buf.size)
                try {
                    sock.receive(dgram)
                    val pkt = CursorPlaneProtocol.decode(dgram.data, dgram.length) ?: continue
                    if (lastSeq >= 0 && !CursorPlaneProtocol.isNewer(pkt.seq, lastSeq)) {
                        continue
                    }
                    lastSeq = pkt.seq
                    if (!ackSent) {
                        ackSent = true
                        runCatching {
                            sock.send(DatagramPacket(ackBytes, ackBytes.size, dgram.address, dgram.port))
                        }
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

    fun stop() {
        running.set(false)
        runCatching { socket?.close() }
        socket = null
        thread?.interrupt()
        thread = null
    }
}
