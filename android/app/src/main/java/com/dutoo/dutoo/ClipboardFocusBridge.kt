@file:Suppress("ReturnCount")

package com.dutoo.dutoo

import android.content.Context
import com.dutoo.dutoo.protocol.ClipDescriptionInfo
import com.dutoo.dutoo.protocol.ClipboardControl
import com.dutoo.dutoo.protocol.ClipboardFocusPolicy
import com.dutoo.dutoo.protocol.ClipboardPolicy
import com.dutoo.dutoo.protocol.ClipboardReadResult

/**
 * Hooks DisplayActivity focus into the clipboard engine (Spec 022 FR-022-25).
 * Stores a pending focus read for the session path to drain with a live context.
 */
object ClipboardFocusBridge {
    private var lastReadAtMs: Long? = null
    private var lastTimestampMs: Long? = null

    @Volatile
    var pending: PendingFocus? = null
        private set

    data class PendingFocus(
        val info: ClipDescriptionInfo,
        val text: ClipboardReadResult,
        val nowMs: Long
    )

    fun onFocusGained(context: Context) {
        if (ClipboardControl.sharedHandler == null) return
        val port = AndroidClipboardPort(context)
        val now = System.currentTimeMillis()
        val info = port.descriptionInfo() ?: return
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
        lastReadAtMs = now
        pending = PendingFocus(info, text, now)
    }

    fun takePending(): PendingFocus? {
        val value = pending
        pending = null
        return value
    }
}
