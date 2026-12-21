package com.dutoo.dutoo

/**
 * Per-host and global auto-connect flags plus persisted needs-pairing
 * (FR-020-50, FR-020-52). Pure model; persistence is injected.
 */
@Suppress("TooManyFunctions")
interface AutoConnectSettingsStore {
    fun isGlobalEnabled(): Boolean
    fun setGlobalEnabled(enabled: Boolean)
    fun isHostEnabled(hostIdHex: String): Boolean
    fun setHostEnabled(hostIdHex: String, enabled: Boolean)
    fun needsPairing(hostIdHex: String): Boolean
    fun setNeedsPairing(hostIdHex: String, needs: Boolean)
    fun noticeShown(): Boolean
    fun setNoticeShown(shown: Boolean)

    /** Hosts that have completed a first successful pairing (default on). */
    fun markPaired(hostIdHex: String)
    fun isPaired(hostIdHex: String): Boolean
}

/** In-memory store for tests and as the default until prefs are wired. */
class InMemoryAutoConnectSettings : AutoConnectSettingsStore {
    private var global = true
    private val hostEnabled = mutableMapOf<String, Boolean>()
    private val needsPairing = mutableSetOf<String>()
    private val paired = mutableSetOf<String>()
    private var notice = false

    override fun isGlobalEnabled(): Boolean = global

    override fun setGlobalEnabled(enabled: Boolean) {
        global = enabled
    }

    override fun isHostEnabled(hostIdHex: String): Boolean {
        val key = hostIdHex.lowercase()
        return hostEnabled[key] ?: paired.contains(key)
    }

    override fun setHostEnabled(hostIdHex: String, enabled: Boolean) {
        hostEnabled[hostIdHex.lowercase()] = enabled
    }

    override fun needsPairing(hostIdHex: String): Boolean =
        needsPairing.contains(hostIdHex.lowercase())

    override fun setNeedsPairing(hostIdHex: String, needs: Boolean) {
        val key = hostIdHex.lowercase()
        if (needs) needsPairing.add(key) else needsPairing.remove(key)
    }

    override fun noticeShown(): Boolean = notice

    override fun setNoticeShown(shown: Boolean) {
        notice = shown
    }

    override fun markPaired(hostIdHex: String) {
        val key = hostIdHex.lowercase()
        paired.add(key)
        if (!hostEnabled.containsKey(key)) {
            hostEnabled[key] = true
        }
    }

    override fun isPaired(hostIdHex: String): Boolean =
        paired.contains(hostIdHex.lowercase())
}

object AutoConnectSettingsPolicy {
    fun shouldAutoConnect(
        store: AutoConnectSettingsStore,
        hostIdHex: String
    ): Boolean {
        if (!store.isGlobalEnabled()) return false
        if (store.needsPairing(hostIdHex)) return false
        return store.isHostEnabled(hostIdHex)
    }
}
