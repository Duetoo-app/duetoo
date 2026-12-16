package com.dutoo.dutoo

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import com.dutoo.dutoo.protocol.DiscoveredHost
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlin.coroutines.resume

class DiscoveryService(context: Context) {

    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager

    private val serviceType = "_duetoo._tcp"

    suspend fun discoverHosts(timeoutMs: Long = 5000): List<DiscoveredHost> =
        withContext(Dispatchers.IO) {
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

            DiscoveredHost.uniqueSorted(hosts)
        }
}
