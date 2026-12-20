package com.dutoo.dutoo.protocol

import android.content.Context

/** SharedPreferences clipboard allow per pinned host (Spec 022 Decision 6 / S3). */
class PrefsClipboardConsentStore(
    context: Context,
    prefsName: String = "duetoo_clipboard_consent_v1"
) : ClipboardConsentStore {
    private val prefs = context.applicationContext.getSharedPreferences(
        prefsName,
        Context.MODE_PRIVATE
    )

    private fun key(hostId: ByteArray) =
        hostId.joinToString("") { "%02x".format(it) }

    override fun allowed(hostId: ByteArray): Boolean? {
        val k = key(hostId)
        if (!prefs.contains(k)) return null
        return prefs.getBoolean(k, false)
    }

    override fun setAllowed(hostId: ByteArray, allowed: Boolean) {
        prefs.edit().putBoolean(key(hostId), allowed).apply()
    }

    override fun remove(hostId: ByteArray) {
        prefs.edit().remove(key(hostId)).apply()
    }
}
