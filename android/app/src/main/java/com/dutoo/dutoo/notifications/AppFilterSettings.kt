package com.dutoo.dutoo.notifications

import com.dutoo.dutoo.protocol.NotificationContentMode

/** Per-Mac app filter mode (Spec 023 D4). Default ALLOW_LIST is empty (deny-all). */
enum class AppFilterMode {
    ALLOW_LIST,
    ALL_EXCEPT
}

data class AppFilterSettings(
    val mode: AppFilterMode = AppFilterMode.ALLOW_LIST,
    val packages: Set<String> = emptySet()
) {
    fun allows(packageName: String): Boolean = when (mode) {
        AppFilterMode.ALLOW_LIST -> packageName in packages
        AppFilterMode.ALL_EXCEPT -> packageName !in packages
    }
}

/** Per-Mac notification feature preferences (session-scoped store interface). */
data class NotificationHostSettings(
    val featureEnabled: Boolean = false,
    val filter: AppFilterSettings = AppFilterSettings(),
    val contentMode: Int = NotificationContentMode.FULL,
    val includeSilent: Boolean = false,
    val hidePrivate: Boolean = true
)

/**
 * Isolates per-Mac settings. Implementations may persist; tests use [InMemorySettingsStore].
 * Keys are opaque device-id bytes (never logged as content).
 */
interface SettingsStore {
    fun settings(deviceId: ByteArray): NotificationHostSettings
    fun setSettings(deviceId: ByteArray, settings: NotificationHostSettings)
    fun remove(deviceId: ByteArray)
}

class InMemorySettingsStore : SettingsStore {
    private val byDevice = HashMap<String, NotificationHostSettings>()

    override fun settings(deviceId: ByteArray): NotificationHostSettings =
        byDevice[key(deviceId)] ?: NotificationHostSettings()

    override fun setSettings(deviceId: ByteArray, settings: NotificationHostSettings) {
        byDevice[key(deviceId)] = settings
    }

    override fun remove(deviceId: ByteArray) {
        byDevice.remove(key(deviceId))
    }

    private fun key(deviceId: ByteArray): String =
        deviceId.joinToString("") { b -> "%02x".format(b) }
}
