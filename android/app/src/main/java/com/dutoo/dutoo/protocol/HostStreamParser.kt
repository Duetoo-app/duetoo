package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.Handshake
import com.dutoo.dutoo.HandshakeReply

/**
 * Demux VIDF, DAUT, CTRL, HACK and HERR from one TCP byte stream.
 * Bad magic is skipped one byte at a time.
 */
class HostStreamParser {
    private var data = ByteArray(0)

    /** One demuxed item from the TCP stream. */
    sealed interface Event {
        class Video(val payload: ByteArray) : Event
        class Control(val frame: AuthFrames.Frame) : Event
        class Ctrl(val nonce: ByteArray, val ciphertextAndTag: ByteArray) : Event
        class Handshake(val reply: HandshakeReply) : Event
    }

    /** Events from one [append] call, in the order they were produced. */
    class Result(val events: List<Event> = emptyList()) {
        val videoFrames: List<ByteArray>
            get() = events.filterIsInstance<Event.Video>().map { it.payload }
        val controlFrames: List<AuthFrames.Frame>
            get() = events.filterIsInstance<Event.Control>().map { it.frame }
        val handshake: HandshakeReply?
            get() = events.filterIsInstance<Event.Handshake>().lastOrNull()?.reply
    }

    fun append(chunk: ByteArray): Result {
        if (chunk.isEmpty()) return Result()
        data += chunk
        val events = ArrayList<Event>()
        while (true) {
            if (data.size < 4) break
            val magic = readU32(0)
            when (magic) {
                VIDF -> {
                    if (data.size < 8) break
                    val size = readU32(4)
                    if (size <= 0 || size > MAX_FRAME) {
                        data = data.copyOfRange(1, data.size)
                        continue
                    }
                    val end = 8 + size
                    if (data.size < end) break
                    events.add(Event.Video(data.copyOfRange(8, end)))
                    data = data.copyOfRange(end, data.size)
                }
                AuthFrames.MAGIC -> {
                    when (val decoded = AuthFrames.decode(data)) {
                        AuthFrames.Decode.NeedMore -> break
                        AuthFrames.Decode.Reject -> {
                            data = data.copyOfRange(1, data.size)
                        }
                        is AuthFrames.Decode.Ok -> {
                            events.add(Event.Control(decoded.frame))
                            data = data.copyOfRange(decoded.consumed, data.size)
                        }
                    }
                }
                ControlRecord.MAGIC -> {
                    when (val decoded = ControlRecord.decode(data)) {
                        ControlRecord.Decode.NeedMore -> break
                        ControlRecord.Decode.Reject -> data = data.copyOfRange(1, data.size)
                        is ControlRecord.Decode.Record -> {
                            events.add(Event.Ctrl(decoded.nonce, decoded.ciphertextAndTag))
                            data = data.copyOfRange(decoded.consumed, data.size)
                        }
                    }
                }
                HACK -> {
                    if (data.size < 13) break
                    Handshake.decodeReply(data.copyOfRange(0, 13))
                        ?.let { events.add(Event.Handshake(it)) }
                    data = data.copyOfRange(13, data.size)
                }
                HERR -> {
                    if (data.size < 8) break
                    Handshake.decodeReply(data.copyOfRange(0, 8))
                        ?.let { events.add(Event.Handshake(it)) }
                    data = data.copyOfRange(8, data.size)
                }
                else -> data = data.copyOfRange(1, data.size)
            }
        }
        return Result(events)
    }

    private fun readU32(offset: Int): Int {
        return ((data[offset].toInt() and 0xFF) shl 24) or
            ((data[offset + 1].toInt() and 0xFF) shl 16) or
            ((data[offset + 2].toInt() and 0xFF) shl 8) or
            (data[offset + 3].toInt() and 0xFF)
    }

    private companion object {
        const val VIDF = 0x56494446
        const val HACK = 0x4841434B
        const val HERR = 0x48455252
        const val MAX_FRAME = 10_000_000
    }
}
