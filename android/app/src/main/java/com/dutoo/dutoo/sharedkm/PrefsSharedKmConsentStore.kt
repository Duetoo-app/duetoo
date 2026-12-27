package com.dutoo.dutoo.sharedkm

import android.content.Context
import com.dutoo.dutoo.protocol.SharedKmConsentStore

/**
 * SharedPreferences-backed per-trusted-host consent store for Spec 026 Shared KM.
 * Defaults to `false` (off) for newly paired hosts and clears on Forget/Revoke.
 */
class PrefsSharedKmConsentStore(
    context: Context,
    prefsName: String = "duetoo_shared_km_consent_v1"
) : SharedKmConsentStore {
    private val prefs = context.applicationContext.getSharedPreferences(
        prefsName,
        Context.MODE_PRIVATE
    )

    private fun key(hostId: ByteArray): String =
        hostId.joinToString("") { "%02x".format(it) }

    override fun decision(hostId: ByteArray): Boolean? {
        val k = key(hostId)
        if (!prefs.contains(k)) return null
        return prefs.getBoolean(k, false)
    }

    override fun setAllowed(hostId: ByteArray, allowed: Boolean) {
        prefs.edit().putBoolean(key(hostId), allowed).apply()
    }

    override fun clear(hostId: ByteArray) {
        prefs.edit().remove(key(hostId)).apply()
    }
}
