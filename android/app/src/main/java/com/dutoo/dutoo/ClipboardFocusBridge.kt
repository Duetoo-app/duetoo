@file:Suppress("ReturnCount")

package com.dutoo.dutoo

import android.content.ClipboardManager
import android.content.Context
import com.dutoo.dutoo.protocol.ClipDescriptionInfo
import com.dutoo.dutoo.protocol.ClipboardControl
import com.dutoo.dutoo.protocol.ClipboardFocusPolicy
import com.dutoo.dutoo.protocol.ClipboardPolicy
import com.dutoo.dutoo.protocol.ClipboardReadResult

/**
 * Hooks Android clipboard changes (background listener + activity focus) into the
 * clipboard engine (Spec 022 FR-022-25 + Spec 052 seamless background sync).
 * Stores a pending read for the session path to drain with a live context.
 */
object ClipboardFocusBridge {
    private var lastReadAtMs: Long? = null
    private var lastTimestampMs: Long? = null
    private var listenerRegistered = false
    private var clipListener: ClipboardManager.OnPrimaryClipChangedListener? = null

    @Volatile
    var pending: PendingFocus? = null
        private set

    /** Immediate wake callback so NetworkClient flushes without waiting for socket read timeout. */
    @Volatile
    var onPendingReady: (() -> Unit)? = null

    data class PendingFocus(
        val info: ClipDescriptionInfo,
        val text: ClipboardReadResult,
        val nowMs: Long
    )

    /**
     * Registers an idempotent system clipboard listener so copies in background apps
     * (e.g. WhatsApp) sync immediately when `READ_CLIPBOARD_IN_BACKGROUND` is granted.
     */
    fun startBackgroundListener(context: Context) {
        if (listenerRegistered) return
        val appContext = context.applicationContext
        val manager = appContext.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        val listener = ClipboardManager.OnPrimaryClipChangedListener {
            captureClip(appContext)
        }
        manager.addPrimaryClipChangedListener(listener)
        clipListener = listener
        listenerRegistered = true
    }

    fun onFocusGained(context: Context) {
        startBackgroundListener(context)
        captureClip(context.applicationContext)
    }

    private fun captureClip(context: Context) {
        if (ClipboardControl.sharedHandler == null) return
        val port = AndroidClipboardPort(context)
        val now = System.currentTimeMillis()
        val info = port.descriptionInfo() ?: return
        if (info.extras.containsKey(ClipboardPolicy.EXTRA_DUETOO_CLIP)) return
        val decision = ClipboardFocusPolicy.decide(
            hasFocus = true,
            focusGained = true,
            lastReadAtMs = lastReadAtMs,
            nowMs = now,
            previousTimestampMs = lastTimestampMs,
            currentTimestampMs = info.timestampMs
        )
        if (!decision.readDescription) return
        lastTimestampMs = info.timestampMs
        if (!decision.readContent) return
        if (ClipboardPolicy.precheck(info) != null) return
        val text = port.readText()
        if (text !is ClipboardReadResult.Text) return
        lastReadAtMs = now
        pending = PendingFocus(info, text, now)
        onPendingReady?.invoke()
    }

    fun takePending(): PendingFocus? {
        val value = pending
        pending = null
        return value
    }
}
