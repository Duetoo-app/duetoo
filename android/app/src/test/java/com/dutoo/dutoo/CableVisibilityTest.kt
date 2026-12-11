package com.dutoo.dutoo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * USB cable button visibility and receiver registration for Android 13+/OEM phones
 * that suppress or miss the USB_STATE sticky broadcast.
 */
class CableVisibilityTest {

    @Test
    fun api33PlusRegistersUsbStateAsExportedSystemReceiver() {
        assertFalse(CableLink.usesExportedReceiver(sdkInt = 32))
        assertTrue(CableLink.usesExportedReceiver(sdkInt = 33))
        assertTrue(CableLink.usesExportedReceiver(sdkInt = 34))
        assertEquals(
            CableReceiverMode.EXPORTED,
            CableLink.receiverMode(sdkInt = 33)
        )
        assertEquals(
            CableReceiverMode.LEGACY,
            CableLink.receiverMode(sdkInt = 26)
        )
    }

    @Test
    fun knownComputerUsbStateShowsCableButton() {
        val decision = CableLink.decide(
            UsbCableSignals(
                stateKnown = true,
                connected = true,
                configured = true,
                adb = false,
                usbDeviceAttached = false
            )
        )
        assertTrue(decision.buttonVisible)
        assertFalse(decision.assumeAdbEnabled)
    }

    @Test
    fun knownChargerOnlyHidesCableButton() {
        val decision = CableLink.decide(
            UsbCableSignals(
                stateKnown = true,
                connected = true,
                configured = false,
                adb = false,
                usbDeviceAttached = false
            )
        )
        assertFalse(decision.buttonVisible)
    }

    @Test
    fun suppressedUsbStateStillShowsCableButton() {
        // Realme / Android 13+ can miss sticky USB_STATE when registered
        // NOT_EXPORTED — user must still see "Use USB cable".
        val decision = CableLink.decide(
            UsbCableSignals(
                stateKnown = false,
                connected = false,
                configured = false,
                adb = false,
                usbDeviceAttached = false
            )
        )
        assertTrue(decision.buttonVisible)
        // Unknown adb: try connect so tunnel/debug messages still apply after attempt.
        assertTrue(decision.assumeAdbEnabled)
    }

    @Test
    fun usbManagerDeviceFallbackShowsCableButtonWhenStateMissing() {
        val decision = CableLink.decide(
            UsbCableSignals(
                stateKnown = false,
                connected = false,
                configured = false,
                adb = false,
                usbDeviceAttached = true
            )
        )
        assertTrue(decision.buttonVisible)
        assertTrue(decision.assumeAdbEnabled)
    }

    @Test
    fun disconnectedKnownStateHidesCableButton() {
        val decision = CableLink.decide(
            UsbCableSignals(
                stateKnown = true,
                connected = false,
                configured = false,
                adb = false,
                usbDeviceAttached = false
            )
        )
        assertFalse(decision.buttonVisible)
    }

    @Test
    fun parseStickyIntentNullMeansStateUnknown() {
        val signals = CableLink.signalsFromSticky(
            stickyPresent = false,
            connected = false,
            configured = false,
            adb = false,
            usbDeviceAttached = false
        )
        assertFalse(signals.stateKnown)
        assertTrue(CableLink.decide(signals).buttonVisible)
    }

    @Test
    fun parseStickyIntentPresentKeepsClassicVisibility() {
        val computer = CableLink.signalsFromSticky(
            stickyPresent = true,
            connected = true,
            configured = true,
            adb = true,
            usbDeviceAttached = false
        )
        assertTrue(computer.stateKnown)
        assertTrue(CableLink.decide(computer).buttonVisible)
        assertTrue(CableLink.decide(computer).assumeAdbEnabled)

        val charger = CableLink.signalsFromSticky(
            stickyPresent = true,
            connected = true,
            configured = false,
            adb = false,
            usbDeviceAttached = true
        )
        assertFalse(CableLink.decide(charger).buttonVisible)
    }
}
