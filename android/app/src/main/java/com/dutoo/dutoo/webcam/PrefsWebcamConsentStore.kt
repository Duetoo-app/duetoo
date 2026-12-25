package com.dutoo.dutoo.webcam

import android.content.Context
import com.dutoo.dutoo.protocol.WebcamConsentStore

/**
 * SharedPreferences per-trusted-host consent store for Spec 027 Android Webcam (D4=A).
 * Defaults to `false` (prompt on first request) and clears on Forget/Revoke.
 */
class PrefsWebcamConsentStore(
    context: Context,
    prefsName: String = "duetoo_webcam_consent_v1"
) : WebcamConsentStore {
    private val prefs = context.applicationContext.getSharedPreferences(
        prefsName,
        Context.MODE_PRIVATE
    )

    private fun key(hostId: ByteArray): String =
        hostId.joinToString("") { "%02x".format(it) }

    override fun alwaysAllow(hostId: ByteArray): Boolean = prefs.getBoolean(key(hostId), false)

    override fun setAlwaysAllow(hostId: ByteArray, allow: Boolean) {
        prefs.edit().putBoolean(key(hostId), allow).apply()
    }

    override fun clear(hostId: ByteArray) {
        prefs.edit().remove(key(hostId)).apply()
    }
}
