package com.dutoo.dutoo.protocol

import android.content.Context
import android.os.Build
import com.dutoo.dutoo.NetworkClient
import com.dutoo.dutoo.castapp.ReverseCastControl

/**
 * Production NetworkClient construction. Always uses Android Keystore + pinned-host prefs.
 * Soft/in-memory stores are for unit tests only and must never appear here.
 *
 * [KeystoreDeviceKeyStore] defers StrongBox/Keystore keygen until first use, so
 * constructing on the main thread is cheap; prefer building the client on
 * Dispatchers.IO before connect so ensureKey runs off the UI thread.
 *
 * Lists REVERSE_CAST (`0x0030`) in CAPS when [com.dutoo.dutoo.castapp.EncoderProbe]
 * finds a hardware encoder on API ≥ 29.
 */
object NetworkClients {
    data class StoreTypes(
        val deviceKeyStore: Class<out DeviceKeyStore>,
        val hostPinStore: Class<out HostPinStore>
    )

    /** Classes the production path constructs — asserted by unit tests. */
    fun productionStoreTypes(): StoreTypes = StoreTypes(
        deviceKeyStore = KeystoreDeviceKeyStore::class.java,
        hostPinStore = PrefsHostPinStore::class.java
    )

    fun production(
        hostAndPort: String,
        context: Context,
        scannedQr: QrPairingPayload? = null
    ): NetworkClient {
        val types = productionStoreTypes()
        require(types.deviceKeyStore == KeystoreDeviceKeyStore::class.java) {
            "production path must use KeystoreDeviceKeyStore"
        }
        require(types.hostPinStore == PrefsHostPinStore::class.java) {
            "production path must use PrefsHostPinStore"
        }
        require(types.deviceKeyStore != SoftDeviceKeyStore::class.java) {
            "production path must never use SoftDeviceKeyStore"
        }
        require(types.hostPinStore != InMemoryHostPinStore::class.java) {
            "production path must never use InMemoryHostPinStore"
        }
        val registry = DebugControl.registry()
        val (handlers, wiredRegistry) = ReverseCastControl.augment(
            handlers = DebugControl.handlers(),
            registry = registry,
            apiLevel = Build.VERSION.SDK_INT
        )
        return NetworkClient(
            hostAndPort = hostAndPort,
            deviceKeys = KeystoreDeviceKeyStore(context.applicationContext),
            hostPins = PrefsHostPinStore(context.applicationContext),
            deviceName = DeviceNameSanitizer.sanitize(Build.MODEL),
            scannedQr = scannedQr,
            controlHandlers = handlers,
            controlRegistry = wiredRegistry
        )
    }
}

/** ≤ 32 UTF-8 bytes, strip controls (matches Mac DeviceNameSanitizer). */
object DeviceNameSanitizer {
    fun sanitize(raw: String, maxBytes: Int = 32): String {
        val out = StringBuilder()
        var byteCount = 0
        for (ch in raw) {
            val code = ch.code
            if (code < 0x20 || code == 0x7F) continue
            if (code in 0x202A..0x202E || code in 0x2066..0x2069) continue
            val piece = ch.toString()
            val pieceBytes = piece.toByteArray(Charsets.UTF_8).size
            if (byteCount + pieceBytes > maxBytes) break
            out.append(piece)
            byteCount += pieceBytes
        }
        return if (out.isEmpty()) "Android" else out.toString()
    }
}
