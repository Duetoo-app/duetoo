package com.dutoo.dutoo

import android.content.Context

/** SharedPreferences-backed [AutoConnectSettingsStore] (FR-020-50). */
class PrefsAutoConnectSettings(
    context: Context,
    prefsName: String = "duetoo_auto_connect_v1"
) : AutoConnectSettingsStore {
    private val prefs = context.applicationContext.getSharedPreferences(
        prefsName,
        Context.MODE_PRIVATE
    )

    override fun isGlobalEnabled(): Boolean =
        prefs.getBoolean(KEY_GLOBAL, true)

    override fun setGlobalEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_GLOBAL, enabled).apply()
    }

    override fun isHostEnabled(hostIdHex: String): Boolean {
        val key = hostKey(hostIdHex)
        if (prefs.contains(key)) return prefs.getBoolean(key, true)
        return isPaired(hostIdHex)
    }

    override fun setHostEnabled(hostIdHex: String, enabled: Boolean) {
        prefs.edit().putBoolean(hostKey(hostIdHex), enabled).apply()
    }

    override fun needsPairing(hostIdHex: String): Boolean =
        prefs.getBoolean(needsKey(hostIdHex), false)

    override fun setNeedsPairing(hostIdHex: String, needs: Boolean) {
        prefs.edit().putBoolean(needsKey(hostIdHex), needs).apply()
    }

    override fun noticeShown(): Boolean =
        prefs.getBoolean(KEY_NOTICE, false)

    override fun setNoticeShown(shown: Boolean) {
        prefs.edit().putBoolean(KEY_NOTICE, shown).apply()
    }

    override fun markPaired(hostIdHex: String) {
        val key = hostKey(hostIdHex)
        val edits = prefs.edit().putBoolean(pairedKey(hostIdHex), true)
        if (!prefs.contains(key)) {
            edits.putBoolean(key, true)
        }
        edits.apply()
    }

    override fun isPaired(hostIdHex: String): Boolean =
        prefs.getBoolean(pairedKey(hostIdHex), false)

    private fun hostKey(hostIdHex: String) = "host_${hostIdHex.lowercase()}"
    private fun needsKey(hostIdHex: String) = "needs_${hostIdHex.lowercase()}"
    private fun pairedKey(hostIdHex: String) = "paired_${hostIdHex.lowercase()}"

    companion object {
        private const val KEY_GLOBAL = "global_enabled"
        private const val KEY_NOTICE = "notice_shown"
    }
}
