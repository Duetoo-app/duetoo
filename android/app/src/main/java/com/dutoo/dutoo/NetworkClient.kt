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
        hello: HelloMessage,
        onConfigured: (HandshakeReply.Config) -> Unit,
        onVideoFrame: (ByteArray) -> Unit
    ) = withContext(Dispatchers.IO) {
        val (host, port) = parseHostPort()
        
        socket = Socket(host, port)
        socket!!.tcpNoDelay = true
        inputStream = DataInputStream(socket!!.getInputStream())
        outputStream = DataOutputStream(socket!!.getOutputStream())
        
        outputStream!!.write(Handshake.encodeHello(hello))
        outputStream!!.flush()
        val config = readHandshake()
        isConnected = true
        onConfigured(config)
        
        val frames = VideoFrameBuffer()
        val chunk = ByteArray(64 * 1024)
        while (isConnected) {
            try {
                val count = inputStream!!.read(chunk)
                if (count < 0) break
                for (frame in frames.append(chunk.copyOf(count))) {
                    onVideoFrame(frame)
                }
            } catch (e: Exception) {
                if (isConnected) {
                    throw e
                }
                break
            }
        }
    }
    
    private fun readHandshake(): HandshakeReply.Config {
        val magic = inputStream!!.readInt()
        val packet = ByteBuffer.allocate(13).order(ByteOrder.BIG_ENDIAN)
        packet.putInt(magic)
        when (magic) {
            0x4841434B -> {
                val rest = ByteArray(9)
                inputStream!!.readFully(rest)
                packet.put(rest)
                val reply = Handshake.decodeReply(packet.array())
                if (reply is HandshakeReply.Config) return reply
                throw java.io.IOException("Mac sent a CONFIG the tablet could not read")
            }
            0x48455252 -> {
                val rest = ByteArray(4)
                inputStream!!.readFully(rest)
                packet.put(rest)
                val code = (Handshake.decodeReply(packet.array()) as? HandshakeReply.Error)?.code
                throw java.io.IOException("Mac rejected the handshake (code $code)")
            }
            else -> throw java.io.IOException("Mac did not answer the handshake")
        }
    }
    
    fun writeTouch(event: TouchEvent) {
        if (!isConnected || outputStream == null) return
        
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
    
    @Synchronized
    fun disconnect() {
        isConnected = false

        try {
            // Closing streams unblocks a blocked read() in connect().
            inputStream?.close()
            outputStream?.close()
            socket?.close()
        } catch (_: Exception) {
            // Ignore close errors — disconnect is idempotent.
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
