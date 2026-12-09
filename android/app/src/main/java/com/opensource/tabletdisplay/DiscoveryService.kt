package com.opensource.tabletdisplay

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlin.coroutines.resume

class DiscoveryService(context: Context) {
    
    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    
    private val SERVICE_TYPE = "_tabletdisplay._tcp"
    
    suspend fun discoverHosts(timeoutMs: Long = 5000): List<String> = withContext(Dispatchers.IO) {
        val hosts = mutableListOf<String>()
        
        try {
            withTimeout(timeoutMs) {
                suspendCancellableCoroutine { continuation ->
                    val discoveryListener = object : NsdManager.DiscoveryListener {
                        override fun onDiscoveryStarted(serviceType: String) {
                            // Discovery started
                        }
                        
                        override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                            // Service found, resolve it
                            nsdManager.resolveService(serviceInfo, object : NsdManager.ResolveListener {
                                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                                    // Resolution failed
                                }
                                
                                override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                                    val host = serviceInfo.host.hostAddress
                                    val port = serviceInfo.port
                                    
                                    if (host != null) {
                                        hosts.add("$host:$port")
                                    }
                                }
                            })
                        }
                        
                        override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                            // Service lost
                        }
                        
                        override fun onDiscoveryStopped(serviceType: String) {
                            // Discovery stopped
                        }
                        
                        override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                            continuation.resume(emptyList())
                        }
                        
                        override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                            // Stop failed
                        }
                    }
                    
                    nsdManager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, discoveryListener)
                    
                    // Wait for timeout
                    continuation.invokeOnCancellation {
                        nsdManager.stopServiceDiscovery(discoveryListener)
                    }
                }
            }
        } catch (e: Exception) {
            // Timeout or error
        }
        
        return@withContext hosts
    }
}
