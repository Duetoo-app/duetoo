package com.dutoo.dutoo

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.Socket
import java.nio.ByteBuffer
import java.nio.ByteOrder

class NetworkClient(private val hostAndPort: String) {
    
    private var socket: Socket? = null
    private var inputStream: DataInputStream? = null
    private var outputStream: DataOutputStream? = null
    
    private var isConnected = false
    
    suspend fun testConnection(): Boolean = withContext(Dispatchers.IO) {
        try {
            val (host, port) = parseHostPort()
            val testSocket = Socket()
            testSocket.connect(java.net.InetSocketAddress(host, port), 5000)
            testSocket.close()
            true
        } catch (e: Exception) {
            false
        }
    }
    
    suspend fun connect(
        onConnected: (() -> Unit)? = null,
        onVideoFrame: (ByteArray) -> Unit
    ) = withContext(Dispatchers.IO) {
        val (host, port) = parseHostPort()
        
        socket = Socket(host, port)
        inputStream = DataInputStream(socket!!.getInputStream())
        outputStream = DataOutputStream(socket!!.getOutputStream())
        
        isConnected = true
        
        // Notify that connection is established
        onConnected?.invoke()
        
        // Start receiving video frames
        while (isConnected) {
            try {
                // Read magic number (4 bytes)
                val magic = inputStream!!.readInt()
                
                if (magic != 0x56494446) { // "VIDF"
                    continue
                }
                
                // Read frame size (4 bytes)
                val size = inputStream!!.readInt()
                
                if (size <= 0 || size > 10_000_000) { // Sanity check: max 10MB
                    continue
                }
                
                // Read frame data
                val frameData = ByteArray(size)
                inputStream!!.readFully(frameData)
                
                // Deliver frame
                onVideoFrame(frameData)
                
            } catch (e: Exception) {
                if (isConnected) {
                    throw e
                }
                break
            }
        }
    }
    
    suspend fun sendTouch(event: TouchEvent) = withContext(Dispatchers.IO) {
        if (!isConnected || outputStream == null) return@withContext
        
        try {
            val buffer = ByteBuffer.allocate(13)
            buffer.order(ByteOrder.BIG_ENDIAN)
            
            // Type (1 byte)
            buffer.put(when (event.type) {
                TouchEventType.DOWN -> 0
                TouchEventType.MOVE -> 1
                TouchEventType.UP -> 2
                TouchEventType.SCROLL -> 3
            })
            
            // X (4 bytes float)
            buffer.putFloat(event.x)
            
            // Y (4 bytes float)
            buffer.putFloat(event.y)
            
            // Pressure (4 bytes float)
            buffer.putFloat(event.pressure)
            
            outputStream?.write(buffer.array())
            outputStream?.flush()
        } catch (e: Exception) {
            // Ignore send errors
        }
    }
    
    fun disconnect() {
        isConnected = false
        
        try {
            inputStream?.close()
            outputStream?.close()
            socket?.close()
        } catch (e: Exception) {
            // Ignore close errors
        }
        
        socket = null
        inputStream = null
        outputStream = null
    }
    
    private fun parseHostPort(): Pair<String, Int> {
        val parts = hostAndPort.split(":")
        val host = parts[0]
        val port = if (parts.size > 1) parts[1].toIntOrNull() ?: 7100 else 7100
        return Pair(host, port)
    }
}
