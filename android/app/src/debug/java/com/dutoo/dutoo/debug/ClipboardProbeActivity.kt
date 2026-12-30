package com.dutoo.dutoo.debug

import android.app.Activity
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import android.util.Log

/**
 * Debug-only clipboard probe for hardware checks (Spec 022 §9).
 * Absent from release source sets (FR-022-43).
 *
 * adb shell am start -n com.dutoo.dutoo/.debug.ClipboardProbeActivity \
 *   --es action set --es text 'hello' [--ez sensitive true]
 * adb shell am start -n com.dutoo.dutoo/.debug.ClipboardProbeActivity --es action get
 */
class ClipboardProbeActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val action = intent.getStringExtra("action") ?: "get"
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        when (action) {
            "set" -> {
                val text = intent.getStringExtra("text") ?: ""
                val sensitive = intent.getBooleanExtra("sensitive", false)
                val clip = ClipData.newPlainText("probe", text)
                if (sensitive && Build.VERSION.SDK_INT >= 33) {
                    val extras = PersistableBundle()
                    extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                    clip.description.extras = extras
                }
                clipboard.setPrimaryClip(clip)
                Log.i(TAG, "set ok len=${text.length} sensitive=$sensitive")
            }
            else -> {
                val clip = clipboard.primaryClip
                val text = clip?.getItemAt(0)?.text?.toString()
                Log.i(TAG, "get text=${text ?: "<null>"}")
            }
        }
        finish()
    }

    companion object {
        private const val TAG = "DuetooClipboardProbe"
    }
}
