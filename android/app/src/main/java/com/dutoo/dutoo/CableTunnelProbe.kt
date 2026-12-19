package com.dutoo.dutoo

import java.net.InetSocketAddress
import java.net.Socket

/**
 * Short TCP probe for the USB loopback tunnel (Spec 018 Decision D8).
 * Kept tiny; policy decisions live in [CableConnectPolicy].
 */
object CableTunnelProbe {
    fun isOpen(hostPort: String, timeoutMs: Long): Boolean {
        val parts = hostPort.split(':')
        if (parts.size != 2) return false
        val host = parts[0]
        val port = parts[1].toIntOrNull() ?: return false
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), timeoutMs.toInt())
                true
            }
        } catch (_: Exception) {
            false
        }
    }
}
