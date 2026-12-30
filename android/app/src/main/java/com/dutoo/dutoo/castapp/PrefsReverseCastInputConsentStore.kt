package com.dutoo.dutoo.castapp

import android.content.Context
import com.dutoo.dutoo.protocol.ReverseCastInputConsentStore

/**
 * SharedPreferences-backed per-trusted-host consent store for Spec 025 (Decision D2=A).
 * Every newly paired host starts as View only (`decision == null` -> `isAllowed == false`).
 */
class PrefsReverseCastInputConsentStore(
    context: Context,
    prefsName: String = "duetoo_cast_input_consent_v1"
) : ReverseCastInputConsentStore {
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
