package com.dutoo.dutoo

enum class CableProblem {
    DEBUGGING_OFF,
    TUNNEL_CLOSED
}

enum class CableReceiverMode {
    /** Pre-API 33 registerReceiver without flags. */
    LEGACY,
    /** API 33+ must export the receiver to receive the system USB_STATE sticky. */
    EXPORTED
}

/**
 * Inputs for cable-button visibility. Pure data so unit tests do not need
 * Android framework stubs.
 */
data class UsbCableSignals(
    val stateKnown: Boolean,
    val connected: Boolean = false,
    val configured: Boolean = false,
    val adb: Boolean = false,
    val usbDeviceAttached: Boolean = false
)

/**
 * UI decision for the home-screen cable control.
 *
 * [assumeAdbEnabled] drives the click path: when USB_STATE is missing we still
 * attempt a connect so the user gets tunnel/debug status rather than a stuck
 * hidden button.
 */
data class CableButtonDecision(
    val buttonVisible: Boolean,
    val assumeAdbEnabled: Boolean
)

/**
 * A charger sets connected without configured. A computer enumerates the
 * tablet, which sets configured, and USB debugging sets adb.
 *
 * On Android 13+/OEM phones, registering USB_STATE with RECEIVER_NOT_EXPORTED
 * can miss the sticky broadcast — [decide] then keeps the button visible.
 */
object CableLink {
    const val HOST = "127.0.0.1:7100"
    const val ACTION = "android.hardware.usb.action.USB_STATE"

    fun usesExportedReceiver(sdkInt: Int): Boolean = sdkInt >= 33

    fun receiverMode(sdkInt: Int): CableReceiverMode =
        if (usesExportedReceiver(sdkInt)) {
            CableReceiverMode.EXPORTED
        } else {
            CableReceiverMode.LEGACY
        }

    fun visible(connected: Boolean, configured: Boolean, adb: Boolean): Boolean {
        return connected && (configured || adb)
    }

    fun problem(adb: Boolean, portOpen: Boolean): CableProblem? {
        if (!adb) return CableProblem.DEBUGGING_OFF
        if (!portOpen) return CableProblem.TUNNEL_CLOSED
        return null
    }

    fun signalsFromSticky(
        stickyPresent: Boolean,
        connected: Boolean,
        configured: Boolean,
        adb: Boolean,
        usbDeviceAttached: Boolean
    ): UsbCableSignals {
        return UsbCableSignals(
            stateKnown = stickyPresent,
            connected = connected,
            configured = configured,
            adb = adb,
            usbDeviceAttached = usbDeviceAttached
        )
    }

    fun decide(signals: UsbCableSignals): CableButtonDecision {
        if (!signals.stateKnown) {
            // Sticky missing or suppressed — never hide the cable option.
            // UsbManager attachment is a supporting signal for MainActivity; the
            // button stays visible either way so OEM phones are not stuck.
            return CableButtonDecision(
                buttonVisible = true,
                assumeAdbEnabled = true
            )
        }

        // Classic path: computer (configured/adb). UsbManager alone does not
        // override a known charger-only USB_STATE.
        val buttonVisible = visible(signals.connected, signals.configured, signals.adb)
        return CableButtonDecision(
            buttonVisible = buttonVisible,
            assumeAdbEnabled = signals.adb
        )
    }
}
