package com.dutoo.dutoo

enum class CableProblem {
    DEBUGGING_OFF,
    TUNNEL_CLOSED
}

/**
 * A charger sets connected without configured. A computer enumerates the
 * tablet, which sets configured, and USB debugging sets adb.
 */
object CableLink {
    const val HOST = "127.0.0.1:7100"
    const val ACTION = "android.hardware.usb.action.USB_STATE"

    fun visible(connected: Boolean, configured: Boolean, adb: Boolean): Boolean {
        return connected && (configured || adb)
    }

    fun problem(adb: Boolean, portOpen: Boolean): CableProblem? {
        if (!adb) return CableProblem.DEBUGGING_OFF
        if (!portOpen) return CableProblem.TUNNEL_CLOSED
        return null
    }
}
