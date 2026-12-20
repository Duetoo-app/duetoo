package com.dutoo.dutoo

import com.dutoo.dutoo.protocol.AuthIntent
import com.dutoo.dutoo.protocol.PairingUiState

/**
 * Why a session is being kept open (Spec 020 §4.11.3).
 *
 * The attached UI observer counts as the [DISPLAY_UI] lease; the other kinds
 * are held by features that must outlive `DisplayActivity` (cast, transfer,
 * companion). [AUTO] is reserved for the auto-connect controller.
 */
enum class SessionLeaseKind {
    DISPLAY_UI,
    CAST,
    COMPANION,
    TRANSFER,
    AUTO
}

/** Where a session connects. [qrUri] is set when pairing from a scanned QR. */
data class SessionEndpoint(
    val hostAndPort: String,
    val qrUri: String? = null,
    val authIntent: AuthIntent = AuthIntent.Manual
)

/** Why a session ended. Delivered to the observer and kept in [SessionState.Ended]. */
sealed interface SessionEndReason {
    /** The user tapped Disconnect or cancelled pairing. */
    object UserDisconnect : SessionEndReason

    /** The display screen was dismissed and no other lease kept the link. */
    object UiDismissed : SessionEndReason

    /** No observer and no lease for the grace period (screen off, app left). */
    object DetachedGrace : SessionEndReason

    /** The transport finished without an error (EOF or host-ended session). */
    object HostClosed : SessionEndReason

    /** The transport could not be created or failed while connecting or streaming. */
    data class Failure(val message: String?) : SessionEndReason
}

/** Lifecycle of the single process-wide session. */
sealed interface SessionState {
    object Idle : SessionState

    data class Connecting(val endpoint: SessionEndpoint) : SessionState

    data class Authenticating(
        val endpoint: SessionEndpoint,
        val pairingUi: PairingUiState
    ) : SessionState

    data class Streaming(
        val endpoint: SessionEndpoint,
        val config: HandshakeReply.Config,
        val permission: Int,
        val displayMode: Int?
    ) : SessionState

    data class Ended(val reason: SessionEndReason) : SessionState
}

/**
 * The one UI that draws the session (today `DisplayActivity`). Callbacks may
 * arrive on any thread; the observer marshals to its own.
 */
interface SessionObserver {
    fun onPairingUi(ui: PairingUiState)

    fun onConfigured(config: HandshakeReply.Config)

    fun onVideoFrame(frame: ByteArray)

    fun onEnded(reason: SessionEndReason)
}

/** The socket plus auth machine behind a session; a [NetworkClient] adapter in production. */
interface SessionTransport {
    suspend fun connect(
        hello: HelloMessage,
        onConfigured: (HandshakeReply.Config) -> Unit,
        onVideoFrame: (ByteArray) -> Unit,
        onPairingUi: (PairingUiState) -> Unit
    )

    fun disconnect()

    fun writeTouch(event: TouchEvent)

    /** Spec 021 — offer local files when file-transfer is negotiated. Default: unsupported. */
    fun offerFiles(
        files: List<Triple<com.dutoo.dutoo.protocol.FileSource, String, String>>
    ): Boolean = false
}

/** Creates the transport for an endpoint. Runs on the holder's IO scope. */
fun interface SessionTransportFactory {
    suspend fun create(endpoint: SessionEndpoint): SessionTransport
}

/** Monotonic millisecond clock, injected so grace logic is testable. */
fun interface SessionClock {
    fun nowMs(): Long
}

/** Runs [task] after [delayMs]; the returned function cancels it. */
fun interface SessionScheduler {
    fun schedule(delayMs: Long, task: () -> Unit): () -> Unit
}

/** A claim that keeps the session open until [release] (idempotent). */
interface SessionLease {
    val kind: SessionLeaseKind

    fun release()
}

/** The endpoint of a live session, or null when idle or ended. */
val SessionState.liveEndpoint: SessionEndpoint?
    get() = when (this) {
        is SessionState.Connecting -> endpoint
        is SessionState.Authenticating -> endpoint
        is SessionState.Streaming -> endpoint
        SessionState.Idle, is SessionState.Ended -> null
    }
