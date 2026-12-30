package com.dutoo.dutoo

import android.content.Context
import android.net.ConnectivityManager
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.util.Log
import com.dutoo.dutoo.protocol.DiscoveredHost
import com.dutoo.dutoo.protocol.LanSubnetProbe
import com.dutoo.dutoo.protocol.PrefsHostPinStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.Socket
import kotlin.coroutines.resume

class DiscoveryService(private val context: Context) {

    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager

    private val serviceType = "_duetoo._tcp"

    suspend fun discoverHosts(timeoutMs: Long = 5000): List<DiscoveredHost> =
        withContext(Dispatchers.IO) {
            val mdnsHosts = discoverViaMdns(timeoutMs)
            if (mdnsHosts.isNotEmpty()) {
                return@withContext mdnsHosts
            }
            val fallbackHosts = discoverViaLanProbe()
            if (fallbackHosts.isNotEmpty()) {
                Log.i(TAG, "LAN fallback found ${fallbackHosts.size} host(s)")
            }
            DiscoveredHost.uniqueSorted(fallbackHosts)
        }

    private suspend fun discoverViaMdns(timeoutMs: Long): List<DiscoveredHost> {
        val hosts = mutableListOf<DiscoveredHost>()
        try {
            withTimeout(timeoutMs) {
                suspendCancellableCoroutine { continuation ->
                    val discoveryListener = object : NsdManager.DiscoveryListener {
                        override fun onDiscoveryStarted(serviceType: String) = Unit

                        override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                            nsdManager.resolveService(
                                serviceInfo,
                                object : NsdManager.ResolveListener {
                                    override fun onResolveFailed(
                                        serviceInfo: NsdServiceInfo,
                                        errorCode: Int
                                    ) = Unit

                                    override fun onServiceResolved(
                                        serviceInfo: NsdServiceInfo
                                    ) {
                                        val host = serviceInfo.host?.hostAddress ?: return
                                        val port = serviceInfo.port
                                        val txt = DiscoveredHost.attributesToTxt(
                                            serviceInfo.attributes
                                        )
                                        val instance = serviceInfo.serviceName.orEmpty()
                                        synchronized(hosts) {
                                            hosts.add(
                                                DiscoveredHost.fromResolved(
                                                    host = host,
                                                    port = port,
                                                    instanceName = instance,
                                                    txt = txt
                                                )
                                            )
                                        }
                                    }
                                }
                            )
                        }

                        override fun onServiceLost(serviceInfo: NsdServiceInfo) = Unit

                        override fun onDiscoveryStopped(serviceType: String) = Unit

                        override fun onStartDiscoveryFailed(
                            serviceType: String,
                            errorCode: Int
                        ) {
                            continuation.resume(Unit)
                        }

                        override fun onStopDiscoveryFailed(
                            serviceType: String,
                            errorCode: Int
                        ) = Unit
                    }

                    nsdManager.discoverServices(
                        serviceType,
                        NsdManager.PROTOCOL_DNS_SD,
                        discoveryListener
                    )

                    continuation.invokeOnCancellation {
                        nsdManager.stopServiceDiscovery(discoveryListener)
                    }
                }
            }
        } catch (_: Exception) {
            // Timeout or cancellation — return whatever was resolved.
        }
        return DiscoveredHost.uniqueSorted(hosts)
    }

    /**
     * Fallback for home routers that filter mDNS multicast packets between Wi-Fi clients.
     * Checks saved pinned host IPs first, then quickly probes port 7100 on the active /24 subnet.
     */
    private suspend fun discoverViaLanProbe(): List<DiscoveredHost> = coroutineScope {
        val localIp = localWifiIpv4() ?: return@coroutineScope emptyList()
        val pinned = runCatching { PrefsHostPinStore(context).list() }.getOrDefault(emptyList())
        val targets = LanSubnetProbe.candidates(localIp)
        if (targets.isEmpty()) return@coroutineScope emptyList()

        val found = mutableListOf<DiscoveredHost>()
        val semaphore = Semaphore(MAX_CONCURRENT_PROBES)
        targets.map { ip ->
            async(Dispatchers.IO) {
                semaphore.withPermit {
                    if (isPortOpen(ip, LanSubnetProbe.DEFAULT_PORT, PROBE_TIMEOUT_MS)) {
                        val host = LanSubnetProbe.toDiscoveredHost(
                            host = ip,
                            port = LanSubnetProbe.DEFAULT_PORT,
                            pinned = pinned
                        )
                        synchronized(found) { found.add(host) }
                    }
                }
            }
        }.awaitAll()
        found
    }

    private fun localWifiIpv4(): String? {
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return null
        val network = cm.activeNetwork ?: return null
        val props = cm.getLinkProperties(network) ?: return null
        return props.linkAddresses
            .map { it.address }
            .filterIsInstance<Inet4Address>()
            .firstOrNull { !it.isLoopbackAddress && !it.isLinkLocalAddress }
            ?.hostAddress
    }

    private fun isPortOpen(host: String, port: Int, timeoutMs: Int): Boolean {
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), timeoutMs)
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    companion object {
        private const val TAG = "DuetooDiscovery"
        private const val MAX_CONCURRENT_PROBES = 32
        private const val PROBE_TIMEOUT_MS = 220
    }
}
