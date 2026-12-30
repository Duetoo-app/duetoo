package com.dutoo.dutoo.protocol

import com.dutoo.dutoo.Handshake
import com.dutoo.dutoo.HandshakeReply
import com.dutoo.dutoo.HelloMessage
import com.dutoo.dutoo.HostTrustEvent

interface DeviceKeyStore {
    fun deviceId(): ByteArray
    fun publicKey(): ByteArray
    fun sign(message: ByteArray): ByteArray
}

interface HostPinStore {
    fun pin(hostId: ByteArray, hostPub: ByteArray, hostName: String)
    fun recordLastConnection(
        hostId: ByteArray,
        address: String,
        transport: HostTransport,
        connectedAtMillis: Long
    )
    fun lookup(hostId: ByteArray): Pair<ByteArray, String>?
    fun list(): List<SavedHost>
    fun forget(hostId: ByteArray)
    fun forgetAll()
}

enum class ClientAuthState {
    Connecting,
    WaitingForMac,
    Code,
    Approved,
    Declined,
    Expired,
    TooManyAttempts,
    Failed
}

data class PairingUiState(
    val state: ClientAuthState = ClientAuthState.Connecting,
    val hostName: String = "",
    val hostAddress: String = "",
    val sasFormatted: String = "",
    val secondsLeft: Int = 60,
    val permission: Int = DevicePermission.VIEW_ONLY,
    val message: String = "",
    val showViewOnlyChip: Boolean = false,
    /** Spec 014 — null until host sends DISPLAY_MODE; 0=mirror, 1=extend. */
    val displayMode: Int? = null
) {
    companion object {
        const val WAITING_FOR_STREAM_OVERLAY_MS = 700L
    }
}

object PairingClientCopy {
    fun waitingForHost(hostName: String): String =
        if (hostName.isNotBlank()) "Waiting for $hostName…" else "Waiting for the host…"

    fun waitingForHostDecision(hostName: String): String =
        if (hostName.isNotBlank()) {
            "Waiting for $hostName to accept…"
        } else {
            "Waiting for the host to accept…"
        }

    fun enterCodeOn(hostName: String): String =
        if (hostName.isNotBlank()) "Enter this code on $hostName" else "Enter this code on the host"

    const val NOT_PINNED_HOST = "This is not the host you paired with"
    const val NOT_QR_HOST = "This is not the host from the QR code"
}

data class ClientAuthOutput(
    val framesToSend: List<ByteArray> = emptyList(),
    val ui: PairingUiState? = null,
    val configured: HandshakeReply.Config? = null,
    val abort: Boolean = false,
    /** Spec 020 FR-020-94 — raised on new pin / re-pair and SESSION_END revoke. */
    val hostTrust: HostTrustEvent? = null
)

/**
 * Tablet-side pairing / trusted-reconnect state machine (pure).
 */
@Suppress("LongParameterList", "CyclomaticComplexMethod", "LongMethod", "ReturnCount")
class ClientAuthMachine(
    private val keys: DeviceKeyStore,
    private val pins: HostPinStore,
    private val deviceName: String,
    private val hostAddress: String,
    private val scannedQr: QrPairingPayload? = null,
    private val authIntent: AuthIntent = AuthIntent.Manual,
    private val ephemeralFactory: () -> Pair<ByteArray, ByteArray> = {
        PairingCrypto.generateEphemeral()
    },
    private val nonceFactory: () -> ByteArray = { PairingCrypto.randomBytes(32) },
    private val controlHandlers: List<ControlCapabilityHandler> = emptyList(),
    private val controlRegistry: ControlPolicyRegistry = ControlPolicyRegistry(),
    private val controlClock: () -> Long = { System.nanoTime() / NANOS_PER_MILLI }
) {
    private var state = ClientAuthState.Connecting
    private var ephPriv: ByteArray? = null
    private var ephPub: ByteArray? = null
    private var nonceC: ByteArray? = null
    private var offer: AuthFrames.Offer? = null
    private var identPayload: ByteArray? = null
    private var transcript: ByteArray? = null
    private var sessionKey: ByteArray? = null
    private var permission: Int = DevicePermission.VIEW_ONLY
    private var displayMode: Int? = null
    private var helloSent = false
    private var macAuthenticated = false
    private var awaitingAuthOk = false
    private var awaitingKeyOffer = false
    private var awaitingCryptoOn = false
    private var transportReady = false

    @Volatile
    private var sessionCrypto: TransportCrypto.SessionCryptoState? = null
    private var reconnectNonceH: ByteArray? = null
    private var reconnectHostId: ByteArray? = null
    private var reconnectHostPub: ByteArray? = null
    private var offeredEphH: ByteArray? = null

    val isTransportReady: Boolean get() = transportReady

    private var controlRequested = false
    private val controlScheduler = SendScheduler()
    private val linkAccounting = SendAccountingLedger()
    private var nextScheduledId = 0
    private val controlLock = Any()

    /** Spec 029: null unless the HELLO carried the control sentinel and HACK arrived. */
    @Volatile
    var controlDispatcher: ControlDispatcher? = null
        private set

    fun start(hello: HelloMessage): ClientAuthOutput {
        controlRequested = CapabilityGate.helloControlRevision(hello) != null
        val helloBytes = Handshake.encodeHello(hello.copy(version = 3))
        // Build IDENT with commitment to ephC.
        val (ephPriv, ephPub) = ephemeralFactory()
        this.ephPriv = ephPriv
        this.ephPub = ephPub
        val nonceC = nonceFactory()
        this.nonceC = nonceC
        val commit = PairingCrypto.commitment(
            keys.deviceId(),
            keys.publicKey(),
            nonceC,
            deviceName,
            ephPub
        )
        val ident = AuthFrames.Ident(
            keys.deviceId(),
            keys.publicKey(),
            nonceC,
            commit,
            deviceName
        )
        val payload = ident.encode()
        identPayload = payload
        helloSent = true
        state = ClientAuthState.WaitingForMac
        return ClientAuthOutput(
            framesToSend = listOf(
                helloBytes,
                AuthFrames.encode(AuthFrames.Frame(AuthFrames.Type.IDENT, payload))
            ),
            ui = PairingUiState(
                state = ClientAuthState.WaitingForMac,
                hostAddress = hostAddress,
                message = PairingClientCopy.waitingForHostDecision("")
            )
        )
    }

    @Suppress("CyclomaticComplexMethod")
    fun onControlFrame(frame: AuthFrames.Frame): ClientAuthOutput {
        return when (frame.type) {
            AuthFrames.Type.OFFER -> onOffer(frame.payload)
            AuthFrames.Type.CHALLENGE -> onChallenge(frame.payload)
            AuthFrames.Type.ACCEPT -> onAccept(frame.payload)
            AuthFrames.Type.AUTH_OK -> onAuthOk(frame.payload)
            AuthFrames.Type.KEY_OFFER -> onKeyOffer(frame.payload)
            AuthFrames.Type.CRYPTO_ON -> onCryptoOn(frame.payload)
            AuthFrames.Type.PERMISSION_UPDATE -> {
                val plain = openControlPayload(frame.type, frame.payload)
                    ?: return fail("bad sealed PERMISSION_UPDATE")
                val previous = permission
                permission = plain.firstOrNull()?.toInt()?.and(0xFF)
                    ?: DevicePermission.VIEW_ONLY
                synchronized(controlLock) { controlDispatcher?.permissionDidChange(previous, permission) }
                ClientAuthOutput(
                    ui = PairingUiState(
                        state = ClientAuthState.Approved,
                        permission = permission,
                        showViewOnlyChip = permission == DevicePermission.VIEW_ONLY,
                        hostAddress = hostAddress,
                        hostName = offer?.hostName.orEmpty(),
                        displayMode = displayMode
                    )
                )
            }
            AuthFrames.Type.DISPLAY_MODE -> {
                val plain = openControlPayload(frame.type, frame.payload)
                    ?: return fail("bad sealed DISPLAY_MODE")
                val notify = AuthFrames.DisplayModeNotify.decode(plain)
                val previousMode = displayMode
                if (notify != null) {
                    displayMode = notify.mode
                }
                // Keepalive reuses DISPLAY_MODE (FR-020-22): only emit UI when
                // the mode actually changes so the waiting overlay does not restart.
                if (displayMode == previousMode) {
                    return ClientAuthOutput()
                }
                ClientAuthOutput(
                    ui = PairingUiState(
                        state = if (state == ClientAuthState.Approved) {
                            ClientAuthState.Approved
                        } else {
                            state
                        },
                        permission = permission,
                        showViewOnlyChip = permission == DevicePermission.VIEW_ONLY,
                        hostAddress = hostAddress,
                        hostName = offer?.hostName.orEmpty(),
                        displayMode = displayMode
                    )
                )
            }
            AuthFrames.Type.SESSION_END -> {
                val plain = if (sessionCrypto != null) {
                    openControlPayload(frame.type, frame.payload)
                        ?: return fail("bad sealed SESSION_END")
                } else {
                    frame.payload
                }
                val reason = plain.firstOrNull()?.toInt()?.and(0xFF) ?: 0
                closeControl(
                    if (reason == SESSION_END_REVOKED) ControlCloseReason.Revoked else ControlCloseReason.PeerEnded
                )
                val message = when (reason) {
                    2 -> "Removed from the host's trusted devices"
                    1 -> "Disconnected by the host"
                    else -> "Disconnected"
                }
                state = ClientAuthState.Failed
                sessionCrypto?.zeroize()
                sessionCrypto = null
                transportReady = false
                val revokedId = offer?.hostId ?: reconnectHostId
                ClientAuthOutput(
                    ui = PairingUiState(
                        state = ClientAuthState.Failed,
                        message = message
                    ),
                    abort = true,
                    hostTrust = if (reason == SESSION_END_REVOKED && revokedId != null) {
                        HostTrustEvent.Revoked(revokedId)
                    } else {
                        null
                    }
                )
            }
            else -> ClientAuthOutput()
        }
    }

    fun onHerr(code: Int): ClientAuthOutput {
        state = when (code) {
            AuthFrames.Herr.PAIRING_DENIED -> ClientAuthState.Declined
            AuthFrames.Herr.PAIRING_EXPIRED -> ClientAuthState.Expired
            AuthFrames.Herr.TOO_MANY_ATTEMPTS -> ClientAuthState.TooManyAttempts
            else -> ClientAuthState.Failed
        }
        val host = offer?.hostName.orEmpty()
        return ClientAuthOutput(
            ui = PairingUiState(
                state = state,
                message = AuthFrames.herrMessage(code, host),
                hostAddress = hostAddress,
                hostName = host
            ),
            abort = true
        )
    }

    fun onHack(config: HandshakeReply.Config): ClientAuthOutput {
        if (!macAuthenticated || !transportReady) {
            return fail("HACK before transport crypto")
        }
        state = ClientAuthState.Approved
        startControlChannel()
        return ClientAuthOutput(
            configured = config,
            ui = PairingUiState(
                state = ClientAuthState.Approved,
                permission = permission,
                showViewOnlyChip = permission == DevicePermission.VIEW_ONLY,
                hostName = offer?.hostName.orEmpty(),
                hostAddress = hostAddress
            )
        )
    }

    fun openVideoFrame(payload: ByteArray): ByteArray? {
        val crypto = sessionCrypto ?: return null
        if (payload.size < TransportCrypto.OVERHEAD) return null
        val nonce = payload.copyOfRange(0, TransportCrypto.NONCE_SIZE)
        val ct = payload.copyOfRange(TransportCrypto.NONCE_SIZE, payload.size)
        return try {
            crypto.open(EncryptedRecordKind.VIDEO, nonce, ct)
        } catch (_: Exception) {
            null
        }
    }

    /** Opens one inbound `CTRL` record in wire order; a record that does not open ends the session. */
    fun onControlRecord(nonce: ByteArray, ciphertextAndTag: ByteArray): ClientAuthOutput {
        val dispatcher = controlDispatcher ?: return fail("CTRL without control gate")
        val plain = try {
            sessionCrypto?.open(EncryptedRecordKind.CTRL, nonce, ciphertextAndTag)
        } catch (_: Exception) {
            null
        }
        if (plain == null) {
            closeControl(ControlCloseReason.CryptoFailure)
            return fail("ctrl open failed")
        }
        synchronized(controlLock) { dispatcher.receive(plain) }
        return ClientAuthOutput()
    }

    /** Queues a feature message; sealing happens in [sealPendingControl] under the writer lock. */
    fun sendControl(message: ControlMessage): ControlSendResult {
        val dispatcher = controlDispatcher ?: return ControlSendResult.Unavailable(ControlUnavailable.NOT_READY)
        return synchronized(controlLock) { dispatcher.send(message) }
    }

    /** Runs an async control-dispatcher mutation under [controlLock]. */
    fun withControlLock(block: () -> Unit) {
        synchronized(controlLock) { block() }
    }

    /**
     * Seals queued `CTRL` messages in scheduler order (seal at dequeue). Call only inside the
     * serialized record writer so the counter order is the wire order.
     */
    fun sealPendingControl(): List<ByteArray> {
        val dispatcher = controlDispatcher ?: return emptyList()
        val crypto = sessionCrypto ?: return emptyList()
        val now = controlClock()
        synchronized(controlLock) {
            dispatcher.drainOutbound().forEach { enqueueControl(dispatcher, it, now) }
        }
        return controlScheduler.drain(now, ControlLinkHealth.from(linkAccounting, now)) { send ->
            try {
                val (nonce, sealed) = crypto.seal(EncryptedRecordKind.CTRL, send.payload)
                ControlRecord.encode(nonce, sealed)
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun enqueueControl(dispatcher: ControlDispatcher, message: ControlMessage, now: Long) {
        val payload = message.encode()
        controlScheduler.enqueue(
            ScheduledSend(
                nextScheduledId++,
                dispatcher.sendClass(message),
                payload.size + TransportCrypto.OVERHEAD + CTRL_RECORD_PREFIX,
                now,
                payload = payload
            )
        )
    }

    /** The socket ended without a typed reason; handlers hear `ConnectionLost` once. */
    fun onTransportClosed() {
        synchronized(controlLock) { controlDispatcher?.sessionDidClose() }
    }

    /** Auto-reconnect abort when the host sends OFFER (FR-020-16). */
    private fun abortNeedsPairing(hostName: String): ClientAuthOutput {
        state = ClientAuthState.Failed
        return ClientAuthOutput(
            framesToSend = listOf(
                AuthFrames.encode(
                    AuthFrames.Frame(AuthFrames.Type.ABORT, byteArrayOf(1))
                )
            ),
            abort = true,
            ui = PairingUiState(
                state = ClientAuthState.Failed,
                hostName = hostName,
                hostAddress = hostAddress,
                message = "$hostName needs to be paired again"
            )
        )
    }

    fun sealTouchPacket(plaintext13: ByteArray): ByteArray? {
        val crypto = sessionCrypto ?: return null
        if (!transportReady) return null
        return try {
            val (nonce, sealed) = crypto.seal(EncryptedRecordKind.TOUCH, plaintext13)
            EncryptedRecord.encodeTouch(nonce, sealed)
        } catch (_: Exception) {
            null
        }
    }

    fun cancel(): ClientAuthOutput {
        return ClientAuthOutput(
            framesToSend = listOf(
                AuthFrames.encode(
                    AuthFrames.Frame(AuthFrames.Type.ABORT, byteArrayOf(1))
                )
            ),
            abort = true,
            ui = PairingUiState(state = ClientAuthState.Failed, message = "Cancelled")
        )
    }

    val currentPermission: Int get() = permission
    val currentState: ClientAuthState get() = state
    val intent: AuthIntent get() = authIntent

    /** Host id for the live offer / challenge, if any. */
    fun currentHostId(): ByteArray? =
        offer?.hostId ?: reconnectHostId

    /** True when a DISPLAY_MODE frame should arm the link watchdog. */
    fun isStreamingApproved(): Boolean =
        state == ClientAuthState.Approved && transportReady

    private fun onOffer(payload: ByteArray): ClientAuthOutput {
        if (state != ClientAuthState.WaitingForMac) {
            return fail("OFFER out of state")
        }
        val offer = AuthFrames.Offer.decode(payload) ?: return fail("bad offer")
        val existing = pins.lookup(offer.hostId)
        if (existing != null && !existing.first.contentEquals(offer.hostPub)) {
            return fail(PairingClientCopy.NOT_PINNED_HOST)
        }
        if (authIntent == AuthIntent.AutoReconnect) {
            return abortNeedsPairing(offer.hostName)
        }
        val qr = scannedQr
        if (qr != null) {
            if (!qr.hostId.contentEquals(offer.hostId)) {
                return fail(PairingClientCopy.NOT_QR_HOST)
            }
            val fp = PairingCrypto.hostFingerprint(offer.hostPub)
            if (!fp.contentEquals(qr.fingerprint)) {
                return fail(PairingClientCopy.NOT_QR_HOST)
            }
        }
        this.offer = offer
        val ephPriv = ephPriv ?: return fail("no eph")
        val ephPub = ephPub ?: return fail("no eph")
        val identPayload = identPayload ?: return fail("no ident")
        val T = PairingCrypto.transcript(identPayload, payload, ephPub)
        val sigC = keys.sign(PairingCrypto.DEVICE_SIG + T)
        val z = PairingCrypto.ecdh(ephPriv, offer.ephH)
        val nonceC = nonceC ?: return fail("no nonce")
        val K = PairingCrypto.sessionKey(z, nonceC, offer.nonceH)
        val sas = PairingCrypto.sasDigits(T)
        this.transcript = T
        this.sessionKey = K
        val reveal = ephPub + sigC
        if (qr != null) {
            val qrKey = PairingCrypto.qrKey(qr.token, nonceC, offer.nonceH)
            val proof = PairingCrypto.qrProof(qrKey, T, qr.qid, keys.deviceId())
            val qrPayload = AuthFrames.QrProof(qr.qid, proof).encode()
            state = ClientAuthState.WaitingForMac
            return ClientAuthOutput(
                framesToSend = listOf(
                    AuthFrames.encode(AuthFrames.Frame(AuthFrames.Type.REVEAL, reveal)),
                    AuthFrames.encode(
                        AuthFrames.Frame(AuthFrames.Type.QR_PROOF, qrPayload)
                    )
                ),
                ui = PairingUiState(
                    state = ClientAuthState.WaitingForMac,
                    hostName = offer.hostName,
                    hostAddress = hostAddress,
                    message = PairingClientCopy.waitingForHostDecision(offer.hostName)
                )
            )
        }
        state = ClientAuthState.Code
        return ClientAuthOutput(
            framesToSend = listOf(
                AuthFrames.encode(AuthFrames.Frame(AuthFrames.Type.REVEAL, reveal))
            ),
            ui = PairingUiState(
                state = ClientAuthState.Code,
                hostName = offer.hostName,
                hostAddress = hostAddress,
                sasFormatted = PairingCrypto.formatSas(sas),
                secondsLeft = offer.ttlSec,
                message = PairingClientCopy.enterCodeOn(offer.hostName)
            )
        )
    }

    private fun onChallenge(payload: ByteArray): ClientAuthOutput {
        if (state != ClientAuthState.WaitingForMac) {
            return fail("CHALLENGE out of state")
        }
        val challenge = AuthFrames.Challenge.decode(payload) ?: return fail("bad challenge")
        val pinned = pins.lookup(challenge.hostId)
        if (pinned == null) {
            return fail(PairingClientCopy.NOT_PINNED_HOST)
        }
        val (hostPub, hostName) = pinned
        val nonceC = nonceC ?: return fail("no nonce")
        val message = PairingCrypto.HOST_REAUTH + nonceC + challenge.nonceH +
            keys.deviceId() + challenge.hostId
        if (!PairingCrypto.verify(hostPub, message, challenge.hostSig)) {
            return fail(PairingClientCopy.NOT_PINNED_HOST)
        }
        val proofMsg = PairingCrypto.DEVICE_REAUTH + nonceC + challenge.nonceH +
            keys.deviceId() + challenge.hostId
        val sig = keys.sign(proofMsg)
        offer = AuthFrames.Offer(
            challenge.hostId, hostPub, challenge.nonceH,
            ByteArray(65), 0, hostName
        )
        reconnectNonceH = challenge.nonceH
        reconnectHostId = challenge.hostId
        reconnectHostPub = hostPub
        awaitingAuthOk = true
        awaitingKeyOffer = true
        return ClientAuthOutput(
            framesToSend = listOf(
                AuthFrames.encode(AuthFrames.Frame(AuthFrames.Type.PROOF, sig))
            ),
            ui = PairingUiState(
                state = ClientAuthState.WaitingForMac,
                hostName = hostName,
                hostAddress = hostAddress,
                message = "Reconnecting…"
            )
        )
    }

    private fun onAccept(payload: ByteArray): ClientAuthOutput {
        // SAS path waits in Code; QR path waits in WaitingForMac after QR_PROOF.
        val qrWaiting =
            scannedQr != null && state == ClientAuthState.WaitingForMac
        if (state != ClientAuthState.Code && !qrWaiting) {
            return fail("ACCEPT out of state")
        }
        val accept = AuthFrames.Accept.decode(payload) ?: return fail("bad accept")
        val T = transcript ?: return fail("no transcript")
        val K = sessionKey ?: return fail("no session key")
        val offer = offer ?: return fail("no offer")
        val expectedMac = PairingCrypto.acceptMac(
            K, T, accept.permission, accept.trusted
        )
        if (!expectedMac.contentEquals(accept.mac)) {
            return fail("MITM / bad MAC")
        }
        val hostMsg = PairingCrypto.HOST_SIG + T +
            byteArrayOf(accept.permission.toByte(), if (accept.trusted) 1 else 0)
        if (!PairingCrypto.verify(offer.hostPub, hostMsg, accept.hostSig)) {
            return fail("bad host signature")
        }
        permission = accept.permission
        var pairedEvent: HostTrustEvent? = null
        if (accept.trusted) {
            val existing = pins.lookup(offer.hostId)
            if (existing != null) {
                if (!existing.first.contentEquals(offer.hostPub)) {
                    return fail(PairingClientCopy.NOT_PINNED_HOST)
                }
                // Never overwrite an existing pin; re-pair still raises Paired.
                pairedEvent = HostTrustEvent.Paired(offer.hostId)
            } else {
                pins.pin(offer.hostId, offer.hostPub, offer.hostName)
                pairedEvent = HostTrustEvent.Paired(offer.hostId)
            }
        }
        macAuthenticated = true
        val kRoot = TransportCrypto.rootFromSessionKey(K, T)
        sessionCrypto = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = false,
            kRoot = kRoot
        )
        awaitingCryptoOn = true
        state = ClientAuthState.Approved
        return ClientAuthOutput(
            ui = PairingUiState(
                state = ClientAuthState.Approved,
                hostName = offer.hostName,
                hostAddress = hostAddress,
                permission = permission,
                showViewOnlyChip = permission == DevicePermission.VIEW_ONLY,
                message = "Securing connection…"
            ),
            hostTrust = pairedEvent
        )
    }

    private fun onAuthOk(payload: ByteArray): ClientAuthOutput {
        if (!awaitingAuthOk) {
            return fail("AUTH_OK before PROOF")
        }
        awaitingAuthOk = false
        if (payload.size >= 2) {
            permission = payload[0].toInt() and 0xFF
        }
        // Spec 015: AUTH_OK then KEY_OFFER before CRYPTO_ON / HACK.
        macAuthenticated = false
        state = ClientAuthState.WaitingForMac
        return ClientAuthOutput(
            ui = PairingUiState(
                state = ClientAuthState.WaitingForMac,
                permission = permission,
                showViewOnlyChip = permission == DevicePermission.VIEW_ONLY,
                hostName = offer?.hostName.orEmpty(),
                hostAddress = hostAddress,
                message = "Securing connection…"
            )
        )
    }

    @Suppress("ReturnCount")
    private fun onKeyOffer(payload: ByteArray): ClientAuthOutput {
        if (!awaitingKeyOffer) {
            return fail("KEY_OFFER unexpected")
        }
        val offerFrame = TransportFrames.KeyOffer.decode(payload)
            ?: return fail("bad KEY_OFFER")
        val nonceC = nonceC ?: return fail("no nonce")
        val nonceH = reconnectNonceH ?: return fail("no nonceH")
        val hostId = reconnectHostId ?: return fail("no hostId")
        val hostPub = reconnectHostPub ?: return fail("no hostPub")
        val offerMsg = PairingCrypto.keyOfferMessage(
            nonceC,
            nonceH,
            keys.deviceId(),
            hostId,
            offerFrame.ephH
        )
        if (!PairingCrypto.verify(hostPub, offerMsg, offerFrame.hostSig)) {
            return fail("KEY_OFFER signature")
        }
        awaitingKeyOffer = false
        offeredEphH = offerFrame.ephH
        val (ephPriv, ephPub) = ephemeralFactory()
        val z = try {
            PairingCrypto.ecdh(ephPriv, offerFrame.ephH)
        } catch (_: Exception) {
            return fail("KEY_OFFER ECDH")
        }
        val kRoot = TransportCrypto.rootFromReconnectEcdh(
            z,
            nonceC,
            nonceH,
            keys.deviceId(),
            hostId
        )
        sessionCrypto = TransportCrypto.SessionCryptoState(
            TransportCrypto.schedule(kRoot),
            roleIsHost = false,
            kRoot = kRoot
        )
        awaitingCryptoOn = true
        macAuthenticated = true
        val confirmMsg = PairingCrypto.keyConfirmMessage(
            nonceC,
            nonceH,
            keys.deviceId(),
            hostId,
            offerFrame.ephH,
            ephPub
        )
        val deviceSig = keys.sign(confirmMsg)
        val confirm = TransportFrames.KeyConfirm(ephPub, deviceSig).encode()
        return ClientAuthOutput(
            framesToSend = listOf(
                AuthFrames.encode(
                    AuthFrames.Frame(AuthFrames.Type.KEY_CONFIRM, confirm)
                )
            ),
            ui = PairingUiState(
                state = ClientAuthState.WaitingForMac,
                permission = permission,
                hostName = offer?.hostName.orEmpty(),
                hostAddress = hostAddress,
                message = "Securing connection…"
            )
        )
    }

    @Suppress("ReturnCount")
    private fun onCryptoOn(payload: ByteArray): ClientAuthOutput {
        if (!awaitingCryptoOn) {
            return fail("CRYPTO_ON unexpected")
        }
        val crypto = sessionCrypto ?: return fail("CRYPTO_ON without keys")
        val opened = try {
            crypto.openConfirm(payload)
        } catch (_: Exception) {
            return fail("CRYPTO_ON open failed")
        }
        val expected = TransportFrames.CryptoOn(
            TransportCrypto.SUITE_CHACHA,
            TransportCrypto.ROLE_HOST
        ).plaintext()
        if (!PairingCrypto.constantTimeEqual(opened, expected)) {
            return fail("CRYPTO_ON confirm mismatch")
        }
        awaitingCryptoOn = false
        transportReady = true
        macAuthenticated = true
        state = ClientAuthState.Approved
        val replyPlain = TransportFrames.CryptoOn(
            TransportCrypto.SUITE_CHACHA,
            TransportCrypto.ROLE_DEVICE
        ).plaintext()
        val reply = try {
            crypto.sealConfirm(replyPlain)
        } catch (_: Exception) {
            return fail("CRYPTO_ON seal failed")
        }
        return ClientAuthOutput(
            framesToSend = listOf(
                AuthFrames.encode(
                    AuthFrames.Frame(AuthFrames.Type.CRYPTO_ON, reply)
                )
            ),
            ui = PairingUiState(
                state = ClientAuthState.Approved,
                permission = permission,
                showViewOnlyChip = permission == DevicePermission.VIEW_ONLY,
                hostName = offer?.hostName.orEmpty(),
                hostAddress = hostAddress
            )
        )
    }

    private fun openControlPayload(type: Int, payload: ByteArray): ByteArray? {
        val crypto = sessionCrypto ?: return null
        val sealed = EncryptedRecord.decodeSealedDautPayload(payload) ?: return null
        return try {
            crypto.open(
                EncryptedRecordKind.CONTROL,
                sealed.first,
                sealed.second,
                type
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun startControlChannel() {
        if (!controlRequested || controlDispatcher != null) return
        val dispatcher = ControlDispatcher(
            side = ControlSide.DEVICE,
            deviceId = keys.deviceId(),
            permission = permission,
            registry = controlRegistry,
            handlers = controlHandlers,
            clock = controlClock
        )
        controlDispatcher = dispatcher
        dispatcher.linkHealthProvider = { ControlLinkHealth.from(linkAccounting, controlClock()) }
        synchronized(controlLock) { dispatcher.start() }
    }

    private fun closeControl(reason: ControlCloseReason) {
        val dispatcher = controlDispatcher ?: return
        synchronized(controlLock) {
            dispatcher.sessionWillClose(reason)
            dispatcher.sessionDidClose()
        }
    }

    private fun fail(message: String): ClientAuthOutput {
        state = ClientAuthState.Failed
        sessionCrypto?.zeroize()
        sessionCrypto = null
        transportReady = false
        return ClientAuthOutput(
            abort = true,
            ui = PairingUiState(
                state = ClientAuthState.Failed,
                message = message,
                hostAddress = hostAddress
            )
        )
    }

    private companion object {
        const val NANOS_PER_MILLI = 1_000_000L
        const val SESSION_END_REVOKED = 2
        const val CTRL_RECORD_PREFIX = 8
    }
}
