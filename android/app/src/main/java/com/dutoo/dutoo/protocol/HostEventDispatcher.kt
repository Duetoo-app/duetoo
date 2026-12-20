package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.HandshakeReply
import java.io.IOException

/** Side effects of host stream events (socket writes and UI callbacks). */
interface HostEventSink {
    fun send(frames: List<ByteArray>)
    fun onUi(ui: PairingUiState)
    fun onConfigured(config: HandshakeReply.Config)
    fun onVideoFrame(plain: ByteArray)

    /** Seals and writes any queued `CTRL` records (Spec 029); called after each inbound `CTRL`. */
    fun flushControl()

    /** Spec 020 FR-020-94 — optional; default no-op for older sinks. */
    fun onHostTrust(event: com.dutoo.dutoo.HostTrustEvent) = Unit

    /** Spec 020 S3 — optional notice of a control frame type (for keepalive arming). */
    fun onControlFrame(type: Int) = Unit
}

/**
 * Applies [HostStreamParser.Event]s to the auth machine strictly in the order
 * they were read. Spec 015 counters are strict, so a sealed control frame that
 * follows a video frame must be opened after it.
 */
class HostEventDispatcher(
    private val machine: ClientAuthMachine,
    private val sink: HostEventSink
) {
    enum class Outcome { CONTINUE, ABORT }

    var configured: Boolean = false
        private set

    /** @throws IOException on host error replies and failed video decryption. */
    fun dispatch(events: List<HostStreamParser.Event>): Outcome {
        for (event in events) {
            val outcome = when (event) {
                is HostStreamParser.Event.Control -> onControl(event.frame)
                is HostStreamParser.Event.Handshake -> onHandshake(event.reply)
                is HostStreamParser.Event.Video -> onVideo(event.payload)
                is HostStreamParser.Event.Ctrl -> onCtrl(event)
            }
            if (outcome == Outcome.ABORT) return outcome
        }
        return Outcome.CONTINUE
    }

    private fun onHandshake(reply: HandshakeReply): Outcome = when (reply) {
        is HandshakeReply.Config -> onConfig(reply)
        is HandshakeReply.Error -> {
            apply(machine.onHerr(reply.code))
            throw IOException(AuthFrames.herrMessage(reply.code))
        }
    }

    private fun onConfig(config: HandshakeReply.Config): Outcome {
        val out = machine.onHack(config)
        out.ui?.let(sink::onUi)
        if (out.abort) return Outcome.ABORT
        if (!configured) {
            configured = true
            sink.onConfigured(config)
        }
        return Outcome.CONTINUE
    }

    private fun onVideo(payload: ByteArray): Outcome {
        if (!configured) return Outcome.CONTINUE
        val plain = machine.openVideoFrame(payload)
            ?: throw IOException("video decrypt failed")
        sink.onVideoFrame(plain)
        return Outcome.CONTINUE
    }

    private fun onCtrl(event: HostStreamParser.Event.Ctrl): Outcome {
        val outcome = apply(machine.onControlRecord(event.nonce, event.ciphertextAndTag))
        if (outcome == Outcome.CONTINUE) sink.flushControl()
        return outcome
    }

    private fun apply(out: ClientAuthOutput): Outcome {
        sink.send(out.framesToSend)
        out.ui?.let(sink::onUi)
        out.hostTrust?.let(sink::onHostTrust)
        return if (out.abort) Outcome.ABORT else Outcome.CONTINUE
    }

    private fun onControl(frame: AuthFrames.Frame): Outcome {
        sink.onControlFrame(frame.type)
        return apply(machine.onControlFrame(frame))
    }
}
