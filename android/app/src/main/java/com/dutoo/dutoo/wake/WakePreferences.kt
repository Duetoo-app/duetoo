package com.dutoo.dutoo.wake

import android.content.Context

/**
 * Spec 060 — Stores per-desktop auto-approve wake preferences and background listener toggle.
 */
class WakePreferences(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences(
        "duetoo_wake_prefs_v1",
        Context.MODE_PRIVATE
    )

    var isBackgroundWakeEnabled: Boolean
        get() = prefs.getBoolean("bg_wake_enabled", true)
        set(value) = prefs.edit().putBoolean("bg_wake_enabled", value).apply()

    fun isAutoApproveEnabled(hostFp: String): Boolean =
        prefs.getBoolean("auto_approve_${hostFp.lowercase()}", false)

    fun setAutoApprove(hostFp: String, enabled: Boolean) {
        prefs.edit().putBoolean("auto_approve_${hostFp.lowercase()}", enabled).apply()
    }

    fun clearHost(hostFp: String) {
        prefs.edit().remove("auto_approve_${hostFp.lowercase()}").apply()
    }
}
