package com.dutoo.dutoo.protocol

import android.content.Context
import android.util.Base64
import org.json.JSONObject

/** Pinned host identity keys in private SharedPreferences (excluded from backup by rules). */
class PrefsHostPinStore(
    context: Context,
    prefsName: String = "duetoo_pinned_hosts_v2"
) : HostPinStore {
    private val prefs = context.applicationContext.getSharedPreferences(
        prefsName,
        Context.MODE_PRIVATE
    )

    private fun hostKey(hostId: ByteArray) = hostId.joinToString("") { "%02x".format(it) }

    override fun pin(hostId: ByteArray, hostPub: ByteArray, hostName: String) {
        val key = hostKey(hostId)
        val existing = prefs.getString(key, null)
        val prior = existing?.let { parseSavedHost(hostId, it) }
        evictIfNeeded(updatingKey = key, isNew = existing == null)
        val json = JSONObject()
            .put("hostPub", Base64.encodeToString(hostPub, Base64.NO_WRAP))
            .put("hostName", hostName)
        if (prior != null) {
            json.put("lastAddress", prior.lastAddress)
            json.put("lastTransport", prior.lastTransport.name)
            json.put("lastConnectedAt", prior.lastConnectedAt)
            prior.alias?.let { json.put("alias", it) }
        }
        prefs.edit().putString(key, json.toString()).apply()
    }

    override fun recordLastConnection(
        hostId: ByteArray,
        address: String,
        transport: HostTransport,
        connectedAtMillis: Long
    ) {
        val key = hostKey(hostId)
        val raw = prefs.getString(key, null) ?: return
        val host = parseSavedHost(hostId, raw) ?: return
        val json = JSONObject()
            .put("hostPub", Base64.encodeToString(host.hostPub, Base64.NO_WRAP))
            .put("hostName", host.hostName)
            .put("lastAddress", address)
            .put("lastTransport", transport.name)
            .put("lastConnectedAt", connectedAtMillis)
        host.alias?.let { json.put("alias", it) }
        prefs.edit().putString(key, json.toString()).apply()
    }

    override fun lookup(hostId: ByteArray): Pair<ByteArray, String>? {
        val raw = prefs.getString(hostKey(hostId), null) ?: return null
        val host = parseSavedHost(hostId, raw) ?: return null
        return host.hostPub to host.hostName
    }

    override fun list(): List<SavedHost> {
        return prefs.all.mapNotNull { (key, raw) ->
            savedHostFromPrefsEntry(key, raw)
        }
    }

    private fun savedHostFromPrefsEntry(key: Any?, raw: Any?): SavedHost? {
        if (key !is String || raw !is String) {
            return null
        }
        val id = key.decodeHex() ?: return null
        return parseSavedHost(id, raw)
    }

    override fun forget(hostId: ByteArray) {
        prefs.edit().remove(hostKey(hostId)).apply()
    }

    override fun forgetAll() {
        prefs.edit().clear().apply()
    }

    private fun evictIfNeeded(updatingKey: String, isNew: Boolean) {
        if (!isNew) return
        val entries = prefs.all.entries
            .filter { it.key is String && it.value is String }
        if (entries.size < SavedHostsPresenter.MAX_SAVED_HOSTS) return
        val hosts = entries.mapNotNull { (k, v) ->
            if (k == updatingKey) return@mapNotNull null
            val id = (k as String).decodeHex() ?: return@mapNotNull null
            parseSavedHost(id, v as String)?.let { k to it.lastConnectedAt }
        }
        val victim = hosts.minByOrNull { it.second }?.first ?: return
        prefs.edit().remove(victim).apply()
    }

    private fun parseSavedHost(hostId: ByteArray, raw: String): SavedHost? {
        return try {
            val json = JSONObject(raw)
            val pub = Base64.decode(json.getString("hostPub"), Base64.NO_WRAP)
            val transport = runCatching {
                HostTransport.valueOf(json.optString("lastTransport", HostTransport.WIFI.name))
            }.getOrDefault(HostTransport.WIFI)
            SavedHost(
                hostId = hostId,
                hostPub = pub,
                hostName = json.getString("hostName"),
                lastAddress = json.optString("lastAddress", ""),
                lastTransport = transport,
                lastConnectedAt = json.optLong("lastConnectedAt", 0L),
                alias = json.optString("alias").takeIf { it.isNotEmpty() }
            )
        } catch (_: Exception) {
            null
        }
    }
}
