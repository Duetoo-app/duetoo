// swiftlint:disable file_length type_body_length function_body_length cyclomatic_complexity
// Spec 012 host auth state machine — length/complexity are inherent to the table.
import Foundation

public enum HostSessionState: Equatable, Sendable {
    case awaitHello
    case awaitIdent
    case challenged
    case awaitingHostDecision
    case offered
    case pendingApproval
    case acceptSent
    case authenticated
    /// Spec 015 — trusted reconnect ECDH (KEY_CONFIRM).
    case awaitingKeyConfirm
    /// Spec 015 — waiting for peer CRYPTO_ON before HACK/streaming.
    case awaitingCryptoAck
    case streaming
    case closed
}

public enum HostSessionEvent: Equatable, Sendable {
    case needsIncomingPrompt(
        deviceId: Data,
        name: String,
        address: String,
        transport: DeviceTransport,
        deadlineNanos: UInt64,
        queuedCount: Int
    )
    case needsPairingPanel(
        deviceId: Data,
        name: String,
        address: String,
        transport: DeviceTransport,
        sas: UInt32,
        deadlineNanos: UInt64
    )
    case authenticated(
        hello: HelloMessage,
        reply: HandshakeReply,
        permission: DevicePermission,
        deviceId: Data,
        name: String,
        trusted: Bool,
        trigger: AutoStartTrigger
    )
    case permissionChanged(DevicePermission)
    case closed(reason: String)
    case securityLog(String)
    case shouldReleaseMouse
    /// Spec 029: the control channel reached `Ready` or `Failed`. Per-message traffic
    /// goes to registered handlers, so features never add event cases.
    case controlStateChanged(ControlChannelState)
}

public struct HostSessionOutput: Equatable {
    public var framesToSend: [Data]
    public var events: [HostSessionEvent]
    public var touches: [TouchEvent]
    public var closeConnection: Bool
    /// Spec 029: frame index in `framesToSend` to the accounting token that the owner must
    /// pass to `HostSession.sendDidComplete(token:)` once that frame is confirmed sent.
    public var completions: [Int: UInt64] = [:]

    public init(
        framesToSend: [Data] = [],
        events: [HostSessionEvent] = [],
        touches: [TouchEvent] = [],
        closeConnection: Bool = false
    ) {
        self.framesToSend = framesToSend
        self.events = events
        self.touches = touches
        self.closeConnection = closeConnection
    }

    public static func == (lhs: HostSessionOutput, rhs: HostSessionOutput) -> Bool {
        lhs.framesToSend == rhs.framesToSend
            && lhs.events == rhs.events
            && lhs.touches == rhs.touches
            && lhs.closeConnection == rhs.closeConnection
    }

    public static var empty: HostSessionOutput { HostSessionOutput() }

    mutating func merge(_ other: HostSessionOutput) {
        for (index, token) in other.completions {
            completions[framesToSend.count + index] = token
        }
        framesToSend.append(contentsOf: other.framesToSend)
        events.append(contentsOf: other.events)
        touches.append(contentsOf: other.touches)
        closeConnection = closeConnection || other.closeConnection
    }
}

/// Per-socket host auth / streaming state machine (pure; no queues).
public final class HostSession {
    public private(set) var state: HostSessionState = .awaitHello
    public private(set) var permission: DevicePermission = .viewOnly
    /// Spec 014 — Mirror/Extend; restored from TrustRecord when remembered.
    public private(set) var displayMode: DisplayMode = .mirror
    public private(set) var deviceId: Data?
    public private(set) var deviceName: String = ""
    public private(set) var hello: HelloMessage?
    public private(set) var negotiatedReply: HandshakeReply?

    public let remoteAddress: String
    public let transport: DeviceTransport
    public let sessionToken: ObjectIdentifier
    public let limits: PairingLimits

    private let crypto: PairingCryptoProvider
    private let aead: AeadCryptoProvider
    private let store: TrustedDeviceStore
    private let policy: PairingPolicy
    private let incoming: IncomingRequestPolicy
    private let qrSessions: QrPairingSessionStore?
    private let denylist: DeviceDenylist
    private let trustChanges: TrustChangeBroadcaster
    private let identity: HostIdentity
    private var buffer = Data()
    private var preAuthBytes = 0
    private var startedAt: UInt64
    private var pendingDeadline: UInt64?
    private var attemptsLeft: Int
    private var expectedSAS: UInt32?
    private var transcript: Data?
    private var sessionKey: Data?
    private var nonceC: Data?
    private var nonceH: Data?
    private var ephHPriv: Data?
    private var transportEphHPriv: Data?
    private var transportEphHPub: Data?
    private var devicePub: Data?
    private var identPayload: Data?
    private var offerPayload: Data?
    private var trustOnAccept = true
    private var countedAsUnauth = true
    private var fromTrustedReconnect = false
    private var sessionCrypto: SessionCryptoState?
    private var pendingAuthTrusted = false
    private var hackReply: HandshakeReply?
    /// Live panel toggles applied when a QR_PROOF arrives (FR-088).
    public var qrApprovalPermission: DevicePermission = .viewOnly
    public var qrApprovalRemember: Bool = true
    public var startStreamingImmediately: Bool = true
    private let releaseUnauth: (String) -> Void
    private let controlHandlers: [ControlCapabilityHandler]
    private let controlRegistry: ControlPolicyRegistry
    private let controlClock: () -> Int
    private var lastControlState: ControlChannelState = .off
    private let controlScheduler = SendScheduler()
    private var nextScheduledId = 0
    private var bulkTokens: Set<UInt64> = []
    private let bulkArbiter: BulkArbiter?
    private let arbiterSession: Int?
    /// Bytes handed to the socket and not yet confirmed; the owner feeds completions back.
    public let linkAccounting = SendAccountingLedger()
    /// Spec 029: present only when the client's HELLO carried the control sentinel.
    public private(set) var controlDispatcher: ControlDispatcher?
    /// Spec 020 S3: last time this session produced outbound bytes (monotonic).
    private var lastOutboundNanos: UInt64?

    private enum NextDaut: Equatable {
        case frame(AuthFrames.Frame)
        case needMore
        case malformed
    }

    public var isReady: Bool {
        switch state {
        case .streaming, .authenticated, .acceptSent,
             .awaitingKeyConfirm, .awaitingCryptoAck:
            return true
        default:
            return false
        }
    }

    public var canReceiveVideo: Bool {
        state == .streaming && sessionCrypto != nil
    }

    public var isPendingApproval: Bool {
        state == .pendingApproval || state == .awaitingHostDecision
    }

    public var isAwaitingHostDecision: Bool {
        state == .awaitingHostDecision
    }

    /// Pairing panel countdown deadline (uptime nanoseconds); nil when not pending.
    public var pendingDeadlineNanos: UInt64? { pendingDeadline }

    public init(
        remoteAddress: String,
        transport: DeviceTransport,
        sessionToken: ObjectIdentifier,
        identity: HostIdentity,
        crypto: PairingCryptoProvider,
        aead: AeadCryptoProvider,
        store: TrustedDeviceStore,
        policy: PairingPolicy,
        incoming: IncomingRequestPolicy = IncomingRequestPolicy(),
        qrSessions: QrPairingSessionStore? = nil,
        denylist: DeviceDenylist = DeviceDenylist(),
        trustChanges: TrustChangeBroadcaster = TrustChangeBroadcaster(),
        limits: PairingLimits = .default,
        now: UInt64,
        releaseUnauth: @escaping (String) -> Void = { _ in },
        controlHandlers: [ControlCapabilityHandler] = [],
        controlRegistry: ControlPolicyRegistry = ControlPolicyRegistry(),
        controlClock: @escaping () -> Int = {
            Int(ProcessInfo.processInfo.systemUptime * 1_000)
        },
        bulkArbiter: BulkArbiter? = nil
    ) {
        self.remoteAddress = remoteAddress
        self.transport = transport
        self.sessionToken = sessionToken
        self.identity = identity
        self.crypto = crypto
        self.aead = aead
        self.store = store
        self.policy = policy
        self.incoming = incoming
        self.qrSessions = qrSessions
        self.denylist = denylist
        self.trustChanges = trustChanges
        self.limits = limits
        self.startedAt = now
        self.attemptsLeft = limits.maxCodeAttempts
        self.releaseUnauth = releaseUnauth
        self.controlHandlers = controlHandlers
        self.controlRegistry = controlRegistry
        self.controlClock = controlClock
        self.bulkArbiter = bulkArbiter
        self.arbiterSession = bulkArbiter?.register()
    }

    deinit {
        if countedAsUnauth {
            releaseUnauth(remoteAddress)
        }
    }

    public func receive(_ data: Data, now: UInt64) -> HostSessionOutput {
        var output = HostSessionOutput()
        if state == .closed {
            return output
        }
        let timeout = tickTimeout(now: now)
        output.merge(timeout)
        if output.closeConnection { return output }

        if !isReady {
            preAuthBytes += data.count
            if preAuthBytes > limits.preAuthByteBudget {
                return fail(
                    .authFailed,
                    log: "pre-auth byte budget exceeded from \(remoteAddress)",
                    now: now
                )
            }
        }

        buffer.append(data)

        // Drain across state transitions so REVEAL+QR_PROOF in one TCP read
        // completes the QR one-shot without opening the typed-code panel.
        var guardCount = 0
        while !output.closeConnection, state != .closed, guardCount < 8 {
            guardCount += 1
            let before = state
            let beforeCount = buffer.count
            switch state {
            case .awaitHello:
                output.merge(handleHello(now: now))
            case .awaitIdent:
                output.merge(handleIdent(now: now))
            case .challenged:
                output.merge(handleProof(now: now))
            case .awaitingHostDecision:
                output.merge(handleAwaitingHostDecisionBytes(now: now))
            case .offered:
                output.merge(handleReveal(now: now))
            case .pendingApproval:
                output.merge(handlePendingApprovalBytes(now: now))
            case .acceptSent, .authenticated:
                break
            case .awaitingKeyConfirm:
                output.merge(handleKeyConfirm(now: now))
            case .awaitingCryptoAck:
                output.merge(handleCryptoAck(now: now))
            case .streaming:
                output.merge(handleStreamingBytes())
            case .closed:
                break
            }
            if state == before, buffer.count == beforeCount { break }
            if state == .streaming || state == .acceptSent { break }
        }
        // QR one-shot: drop pairing-panel event once past approval (crypto may
        // still be finishing — authenticated fires after CRYPTO_ON).
        if state == .awaitingCryptoAck
            || state == .awaitingKeyConfirm
            || state == .streaming
            || output.events.contains(where: {
                if case .authenticated = $0 { return true }
                return false
            }) {
            output.events.removeAll {
                if case .needsPairingPanel = $0 { return true }
                return false
            }
        }
        return output
    }

    /// Accept on the incoming-connection prompt → send OFFER (FR-076).
    public func acceptIncoming(now: UInt64) -> HostSessionOutput {
        guard state == .awaitingHostDecision else { return .empty }
        // Only the session the visible prompt was shown for may Accept.
        guard incoming.visiblePrompt?.sessionToken == sessionToken else {
            return .empty
        }
        _ = incoming.acceptVisible(now: now)
        if !policy.tryClaimPending(session: sessionToken, now: now) {
            // Pairing window / claim for code path.
            policy.openWindow(now: now)
            _ = policy.tryClaimPending(session: sessionToken, now: now)
        }
        return beginOffer(now: now)
    }

    /// Decline on the incoming-connection prompt → HERR 0x0004 (FR-077).
    public func declineIncoming(now: UInt64) -> HostSessionOutput {
        guard state == .awaitingHostDecision else { return .empty }
        guard incoming.visiblePrompt?.sessionToken == sessionToken else {
            return .empty
        }
        _ = incoming.declineVisible(now: now)
        return fail(
            .pairingDenied,
            log: "incoming declined for \(deviceName) \(remoteAddress)",
            now: now
        )
    }

    public func submitCode(
        _ typed: String,
        permission: DevicePermission,
        remember: Bool,
        now: UInt64
    ) -> PairingSubmitOutcome {
        guard state == .pendingApproval,
              let expected = expectedSAS,
              let transcript,
              let sessionKey else {
            return PairingSubmitOutcome(output: .empty, result: .notPending)
        }
        if let deadline = pendingDeadline, now >= deadline {
            let out = fail(
                .pairingExpired,
                log: "pairing expired for \(deviceName) \(remoteAddress)",
                now: now
            )
            return PairingSubmitOutcome(output: out, result: .expired)
        }
        // Clean-reject uninterpretable input (letters / unmapped digits) without
        // burning attempts — Arabic-Indic digits are normalized to ASCII first.
        guard let normalized = PairingCrypto.normalizeSasDigits(typed),
              normalized.count == 6,
              UInt32(normalized) != nil else {
            return PairingSubmitOutcome(output: .empty, result: .invalidInput)
        }
        if !PairingCrypto.sasMatches(typed: normalized, expected: expected) {
            attemptsLeft -= 1
            if attemptsLeft <= 0 {
                policy.recordCodeLockout(
                    keys: lockoutKeys(),
                    now: now
                )
                policy.clearPending(session: sessionToken)
                policy.closeWindow()
                let out = fail(
                    .tooManyAttempts,
                    log: "too many code attempts from \(deviceName) \(remoteAddress)",
                    now: now
                )
                return PairingSubmitOutcome(output: out, result: .lockedOut)
            }
            let out = HostSessionOutput(events: [
                .securityLog(
                    "wrong pairing code from \(deviceName); \(attemptsLeft) left"
                )
            ])
            return PairingSubmitOutcome(
                output: out,
                result: .wrongCode(remaining: attemptsLeft)
            )
        }
        let out = finishPairing(
            permission: permission,
            remember: remember,
            transcript: transcript,
            sessionKey: sessionKey,
            now: now
        )
        return PairingSubmitOutcome(output: out, result: .accepted)
    }

    public func reject(now: UInt64) -> HostSessionOutput {
        if state == .awaitingHostDecision {
            return declineIncoming(now: now)
        }
        guard state == .pendingApproval || state == .offered else { return .empty }
        policy.clearPending(session: sessionToken)
        return fail(
            .pairingDenied,
            log: "pairing denied for \(deviceName) \(remoteAddress)",
            now: now
        )
    }

    public func setDisplayMode(_ mode: DisplayMode) -> HostSessionOutput {
        displayMode = mode
        if let deviceId, trustOnAccept || (try? store.get(deviceId: deviceId)) != nil {
            try? store.updateDisplayMode(deviceId: deviceId, displayMode: mode)
        }
        guard state == .streaming else { return .empty }
        guard let frame = encodeControlFrame(
            type: .displayMode,
            plaintext: Data([mode.rawValue])
        ) else {
            return failCrypto(log: "display mode seal failed")
        }
        return HostSessionOutput(framesToSend: [frame])
    }

    public func setPermission(_ permission: DevicePermission) -> HostSessionOutput {
        guard state == .streaming else { return .empty }
        let previous = self.permission
        self.permission = permission
        if let deviceId, trustOnAccept {
            try? store.updatePermission(deviceId: deviceId, permission: permission)
        }
        var events: [HostSessionEvent] = [.permissionChanged(permission)]
        if previous == .control && permission == .viewOnly {
            events.append(.shouldReleaseMouse)
        }
        guard let frame = encodeControlFrame(
            type: .permissionUpdate,
            plaintext: Data([permission.rawValue])
        ) else {
            return failCrypto(log: "permission seal failed")
        }
        var output = HostSessionOutput(framesToSend: [frame], events: events)
        controlDispatcher?.permissionDidChange(old: previous, new: permission)
        output.merge(pumpControl())
        return output
    }

    public func disconnect(reason: AuthFrames.SessionEndReason) -> HostSessionOutput {
        guard state != .closed else { return .empty }
        controlDispatcher?.sessionWillClose(reason.controlCloseReason)
        var frames: [Data] = []
        if state == .streaming || state == .authenticated || state == .acceptSent
            || state == .awaitingCryptoAck || state == .awaitingKeyConfirm {
            if let frame = encodeControlFrame(
                type: .sessionEnd,
                plaintext: Data([reason.rawValue])
            ) {
                frames.append(frame)
            } else if sessionCrypto == nil {
                frames.append(AuthFrames.encodeSessionEnd(reason))
            }
        }
        var events: [HostSessionEvent] = [
            .closed(reason: "session end \(reason.rawValue)"),
            .securityLog("session ended (\(reason.rawValue)) \(deviceName) \(remoteAddress)")
        ]
        if permission == .control {
            events.append(.shouldReleaseMouse)
        }
        sessionCrypto?.zeroize()
        sessionCrypto = nil
        markClosed()
        policy.clearPending(session: sessionToken)
        return HostSessionOutput(
            framesToSend: frames,
            events: events,
            closeConnection: true
        )
    }

    /// Outcome of sealing one Annex-B frame for this session.
    public enum VideoEncodeOutcome: Equatable, Sendable {
        case sealed(Data)
        case dropAndRequestKeyframe
        case unavailable
    }

    /// Seal Annex-B into a VIDF packet for this session (FR-013 per-session keys).
    public func encodeVideoPacket(_ annexB: Data) -> Data? {
        if case .sealed(let packet) = encodeVideo(annexB) {
            return packet
        }
        return nil
    }

    /// Seal Annex-B; oversize frames request an IDR instead of silent drop.
    public func encodeVideo(_ annexB: Data) -> VideoEncodeOutcome {
        guard state == .streaming, let sessionCrypto else {
            return .unavailable
        }
        do {
            let sealed = try sessionCrypto.seal(kind: .video, plaintext: annexB)
            return .sealed(
                EncryptedRecord.encodeVideo(
                    nonce: sealed.nonce,
                    ciphertextAndTag: sealed.ciphertextAndTag
                )
            )
        } catch TransportCryptoError.plaintextRejected {
            return .dropAndRequestKeyframe
        } catch {
            return .unavailable
        }
    }

    public func forgetAndDisconnect(now: UInt64) -> ForgetOutcome {
        _ = now
        var deleted = true
        if let deviceId {
            deleted = TrustLifecycle(
                store: store,
                denylist: denylist,
                broadcaster: trustChanges
            ).forget(deviceId: deviceId)
        }
        var output = disconnect(reason: .trustRevoked)
        output.events.insert(
            .securityLog("forgot device \(deviceName) \(remoteAddress)"),
            at: 0
        )
        return ForgetOutcome(output: output, deleted: deleted)
    }

    public func tick(now: UInt64) -> HostSessionOutput {
        var output = tickTimeout(now: now)
        if state == .streaming, let controlDispatcher {
            controlDispatcher.tick()
            output.merge(pumpFileTransfer(dispatcher: controlDispatcher))
            output.merge(pumpControl())
        }
        if HostKeepAlivePolicy.shouldSend(
            streaming: state == .streaming,
            cryptoReady: sessionCrypto != nil,
            lastOutboundNanos: lastOutboundNanos,
            now: now
        ), let keepalive = sealedDisplayModeNotify() {
            output.framesToSend.append(keepalive)
        }
        if !output.framesToSend.isEmpty {
            noteOutbound(now: now)
        }
        return output
    }

    /// Records that bytes left this session (video, control, or keepalive).
    public func noteOutbound(now: UInt64) {
        lastOutboundNanos = now
    }

    /// Drive Spec 021 sender/receiver clocks (consent flush, DATA, timeouts).
    public func pumpFileTransfer() -> HostSessionOutput {
        guard state == .streaming, let controlDispatcher else { return .empty }
        var output = pumpFileTransfer(dispatcher: controlDispatcher)
        output.merge(pumpControl())
        return output
    }

    /// Seals and returns any pending control frames queued asynchronously by handlers.
    public func flushControl() -> HostSessionOutput {
        guard state == .streaming else { return .empty }
        return pumpControl()
    }

    private func pumpFileTransfer(
        dispatcher: ControlDispatcher
    ) -> HostSessionOutput {
        guard let handler = dispatcher.capabilityHandler(
            id: ControlCapabilityId.fileTransfer
        ) as? FileTransferHandler else {
            return .empty
        }
        handler.deviceLabel = deviceName
        handler.pump(context: dispatcher)
        return .empty
    }

    /// Queues a feature message and seals whatever the channel releases (Spec 029).
    public func sendControl(
        _ message: ControlMessage
    ) -> (result: ControlSendResult, output: HostSessionOutput) {
        guard state == .streaming, let controlDispatcher else {
            return (.unavailable(.notReady), .empty)
        }
        let result = controlDispatcher.send(message)
        return (result, pumpControl())
    }

    /// The transport ended without a typed reason (I/O error or watchdog).
    public func transportDidClose() {
        controlDispatcher?.sessionDidClose()
    }

    // MARK: - Internals

    private func handleHello(now: UInt64) -> HostSessionOutput {
        while !buffer.isEmpty {
            switch Handshake.decodeHello(buffer) {
            case .needMore:
                return .empty
            case .rejected:
                buffer.removeFirst()
            case .ready(let hello, let consumed):
                buffer.removeFirst(consumed)
                if hello.version == 1 {
                    return fail(
                        .authRequired,
                        log: "legacy v1 HELLO rejected from \(remoteAddress)",
                        now: now
                    )
                }
                if hello.version != Handshake.version {
                    return failCloseHerr(
                        code: AuthFrames.HerrCode.unsupportedVersion.rawValue,
                        log: "unsupported HELLO version from \(remoteAddress)",
                        now: now
                    )
                }
                self.hello = hello
                let decision = Handshake.negotiate(
                    hello,
                    preset: QualityPreset.current(),
                    hostSupportsHevc: HostHevcSupport.isAvailable
                )
                self.negotiatedReply = decision
                if case .error = decision {
                    return HostSessionOutput(
                        framesToSend: [Handshake.encodeReply(decision)],
                        closeConnection: true
                    )
                }
                state = .awaitIdent
                return handleIdent(now: now)
            }
        }
        return .empty
    }

    private func handleIdent(now: UInt64) -> HostSessionOutput {
        switch nextDautFrame() {
        case .needMore:
            return .empty
        case .malformed:
            return fail(
                .authFailed,
                log: "malformed DAUT pre-auth from \(remoteAddress)",
                now: now
            )
        case .frame(let frame):
            guard frame.type == .ident,
                  let ident = AuthFrames.Ident.decode(frame.payload) else {
                return fail(
                    .authFailed,
                    log: "bad IDENT from \(remoteAddress)",
                    now: now
                )
            }
            return processIdent(ident, payload: frame.payload, now: now)
        }
    }

    private func processIdent(
        _ ident: AuthFrames.Ident,
        payload: Data,
        now: UInt64
    ) -> HostSessionOutput {
        let name = DeviceNameSanitizer.sanitize(
            ident.name,
            maxBytes: limits.maxDeviceNameBytes
        )
        deviceId = ident.deviceId
        deviceName = name.isEmpty ? "Unknown device" : name
        devicePub = ident.devicePub
        nonceC = ident.nonceC
        identPayload = payload

        let addressKey = remoteAddress
        let deviceKey = ident.deviceId.map { String(format: "%02x", $0) }.joined()
        if policy.isBlocked(key: addressKey, now: now)
            || policy.isBlocked(key: deviceKey, now: now) {
            return fail(
                .rateLimited,
                log: "rate limited \(deviceName) \(remoteAddress)",
                now: now
            )
        }

        let qrActive = qrSessions?.peekActive(now: now) != nil
        let windowOpen = policy.windowSnapshot(now: now).isOpen
        let denied = denylist.contains(ident.deviceId)
        if !denied, let trusted = try? store.get(deviceId: ident.deviceId) {
            if trusted.devicePub == ident.devicePub {
                // Allow explicit SAS/QR re-pairing when the host opened Pair Device
                // or QR so a device that cleared its local pin is never deadlocked.
                if !(windowOpen || qrActive) {
                    return beginChallenge(trusted: trusted, now: now)
                }
            } else {
                // Trust record exists but public key mismatches — never re-pair.
                policy.recordAuthFailure(key: addressKey, now: now)
                policy.recordAuthFailure(key: deviceKey, now: now)
                return fail(
                    .authFailed,
                    log: "spoofed deviceId/pub mismatch \(deviceName) \(remoteAddress)",
                    now: now
                )
            }
        }

        // Unknown / denylisted (or explicit re-pair) — Rev 2: Pair New Device window
        // or active QR skips the prompt; otherwise IncomingRequestPolicy decides.
        if windowOpen || qrActive {
            // QR may outlive the pairing window (panel closed / window expired).
            // Still allow the claim so we don't HERR busy and hang the tablet.
            if !policy.tryClaimPending(
                session: sessionToken,
                now: now,
                requireOpenWindow: windowOpen
            ) {
                return fail(
                    .busy,
                    log: "pairing busy; rejected \(deviceName) \(remoteAddress)",
                    now: now
                )
            }
            return beginOffer(now: now)
        }

        switch incoming.admitUnknown(
            deviceId: ident.deviceId,
            name: deviceName,
            address: remoteAddress,
            transport: transport,
            sessionToken: sessionToken,
            now: now
        ) {
        case .rejectPaused:
            return fail(
                .pairingClosed,
                log: "incoming paused for unknown \(deviceName) \(remoteAddress)",
                now: now
            )
        case .rejectBusy:
            return fail(
                .busy,
                log: "incoming queue full \(deviceName) \(remoteAddress)",
                now: now
            )
        case .rejectRateLimited:
            return fail(
                .rateLimited,
                log: "incoming rate limited \(deviceName) \(remoteAddress)",
                now: now
            )
        case .enqueue:
            // Stay silent on UI — only the visible prompt may be shown (FR-078).
            state = .awaitingHostDecision
            pendingDeadline = now &+ limits.incomingQueueWaitSeconds * 1_000_000_000
            return HostSessionOutput(events: [
                .securityLog(
                    "incoming queued for \(deviceName) \(remoteAddress)"
                )
            ])
        case .showPrompt:
            state = .awaitingHostDecision
            pendingDeadline = now &+ limits.incomingPromptTimeoutSeconds * 1_000_000_000
            let queued = incoming.queuedCount
            return HostSessionOutput(events: [
                .needsIncomingPrompt(
                    deviceId: ident.deviceId,
                    name: deviceName,
                    address: remoteAddress,
                    transport: transport,
                    deadlineNanos: pendingDeadline ?? now,
                    queuedCount: queued
                ),
                .securityLog(
                    "incoming prompt for \(deviceName) \(remoteAddress)"
                )
            ])
        }
    }

    /// Called when this session is promoted from the queue to the visible prompt.
    public func noteIncomingPromptVisible(deadlineNanos: UInt64) {
        guard state == .awaitingHostDecision else { return }
        pendingDeadline = deadlineNanos
    }

    private func beginChallenge(trusted: TrustRecord, now: UInt64) -> HostSessionOutput {
        permission = trusted.permission
        displayMode = trusted.displayMode
        trustOnAccept = true
        deviceName = trusted.name
        let nonce = crypto.randomBytes(32)
        nonceH = nonce
        guard let nonceC else {
            return fail(.authFailed, log: "missing nonceC", now: now)
        }
        let message = PairingCrypto.hostReauthMessage(
            nonceC: nonceC,
            nonceH: nonce,
            deviceId: trusted.deviceId,
            hostId: identity.hostId
        )
        guard let sig = try? crypto.sign(
            privateKey: identity.privateKey,
            message: message
        ) else {
            return fail(.authFailed, log: "host sign failed", now: now)
        }
        let challenge = AuthFrames.Challenge(
            hostId: identity.hostId,
            nonceH: nonce,
            hostSig: sig
        )
        guard let payload = challenge.encode() else {
            return fail(.authFailed, log: "challenge encode failed", now: now)
        }
        state = .challenged
        return HostSessionOutput(
            framesToSend: [
                AuthFrames.encode(AuthFrames.Frame(type: .challenge, payload: payload))
            ],
            events: [.securityLog("challenge sent to trusted \(trusted.name)")]
        )
    }

    private func handleProof(now: UInt64) -> HostSessionOutput {
        switch nextDautFrame() {
        case .needMore:
            return .empty
        case .malformed:
            return fail(
                .authFailed,
                log: "malformed DAUT during challenge from \(remoteAddress)",
                now: now
            )
        case .frame(let frame):
            return handleProofFrame(frame, now: now)
        }
    }

    private func handleProofFrame(
        _ frame: AuthFrames.Frame,
        now: UInt64
    ) -> HostSessionOutput {
        guard frame.type == .proof,
              let proof = AuthFrames.Proof.decode(frame.payload),
              let deviceId,
              let devicePub,
              let nonceC,
              let nonceH else {
            return fail(.authFailed, log: "bad PROOF", now: now)
        }
        let message = PairingCrypto.deviceReauthMessage(
            nonceC: nonceC,
            nonceH: nonceH,
            deviceId: deviceId,
            hostId: identity.hostId
        )
        guard crypto.verify(
            publicKey: devicePub,
            message: message,
            signature: proof.sig
        ) else {
            policy.recordAuthFailure(key: remoteAddress, now: now)
            policy.recordAuthFailure(
                key: deviceId.map { String(format: "%02x", $0) }.joined(),
                now: now
            )
            return fail(
                .authFailed,
                log: "trusted auth failed for \(deviceName) \(remoteAddress)",
                now: now
            )
        }
        policy.recordSuccess(keys: lockoutKeys())
        fromTrustedReconnect = true
        return beginTrustedKeyExchange(trusted: true, now: now)
    }

    private func beginOffer(now: UInt64) -> HostSessionOutput {
        let ephPriv = crypto.generatePrivateKey()
        guard let ephPub = try? crypto.publicKey(privateKey: ephPriv) else {
            policy.clearPending(session: sessionToken)
            return fail(.authFailed, log: "eph key failed", now: now)
        }
        ephHPriv = ephPriv
        let nonce = crypto.randomBytes(32)
        nonceH = nonce
        let offer = AuthFrames.Offer(
            hostId: identity.hostId,
            hostPub: identity.publicKey,
            nonceH: nonce,
            ephH: ephPub,
            ttlSec: UInt8(min(limits.pendingRequestSeconds, 255)),
            hostName: identity.hostName
        )
        guard let payload = offer.encode() else {
            policy.clearPending(session: sessionToken)
            return fail(.authFailed, log: "offer encode failed", now: now)
        }
        offerPayload = payload
        state = .offered
        pendingDeadline = now &+ (limits.pendingRequestSeconds * 1_000_000_000)
        return HostSessionOutput(
            framesToSend: [
                AuthFrames.encode(AuthFrames.Frame(type: .offer, payload: payload))
            ],
            events: [
                .securityLog("pairing offer to \(deviceName) \(remoteAddress)")
            ]
        )
    }

    private func handleReveal(now: UInt64) -> HostSessionOutput {
        switch nextDautFrame() {
        case .needMore:
            return .empty
        case .malformed:
            return fail(
                .authFailed,
                log: "malformed DAUT during offer from \(remoteAddress)",
                now: now
            )
        case .frame(let frame):
            return handleRevealFrame(frame, now: now)
        }
    }

    private func handleRevealFrame(
        _ frame: AuthFrames.Frame,
        now: UInt64
    ) -> HostSessionOutput {
        guard frame.type == .reveal,
              let reveal = AuthFrames.Reveal.decode(frame.payload),
              let identPayload,
              let offerPayload,
              let devicePub,
              let ephHPriv,
              let nonceC,
              let nonceH else {
            return fail(.authFailed, log: "bad REVEAL", now: now)
        }

        // Recompute commitment covering ephC.
        guard let ident = AuthFrames.Ident.decode(identPayload) else {
            return fail(.authFailed, log: "ident missing", now: now)
        }
        let expectedCommit = PairingCrypto.commitment(
            crypto: crypto,
            deviceId: ident.deviceId,
            devicePub: ident.devicePub,
            nonceC: ident.nonceC,
            name: ident.name,
            ephC: reveal.ephC
        )
        guard expectedCommit == ident.commit else {
            return fail(.authFailed, log: "commit mismatch", now: now)
        }

        let transcriptHash = PairingCrypto.transcript(
            crypto: crypto,
            identPayload: identPayload,
            offerPayload: offerPayload,
            ephC: reveal.ephC
        )
        let sigMessage = PairingCrypto.deviceSigMessage(transcript: transcriptHash)
        guard crypto.verify(
            publicKey: devicePub,
            message: sigMessage,
            signature: reveal.sigC
        ) else {
            return fail(.authFailed, log: "device sig failed", now: now)
        }

        guard let sharedZ = try? crypto.sharedSecret(
            privateKey: ephHPriv,
            peerPublicKey: reveal.ephC
        ) else {
            return fail(.authFailed, log: "ECDH failed", now: now)
        }
        let sessionKeyK = PairingCrypto.sessionKey(
            crypto: crypto,
            sharedZ: sharedZ,
            nonceC: nonceC,
            nonceH: nonceH
        )
        let sas = PairingCrypto.sasDigits(crypto: crypto, transcript: transcriptHash)
        self.transcript = transcriptHash
        self.sessionKey = sessionKeyK
        self.expectedSAS = sas
        self.attemptsLeft = limits.maxCodeAttempts
        self.state = .pendingApproval
        let deadline = pendingDeadline ?? (now &+ limits.pendingRequestSeconds * 1_000_000_000)
        return HostSessionOutput(events: [
            .needsPairingPanel(
                deviceId: ident.deviceId,
                name: deviceName,
                address: remoteAddress,
                transport: transport,
                sas: sas,
                deadlineNanos: deadline
            ),
            .securityLog("pending approval for \(deviceName) \(remoteAddress)")
        ])
    }

    private func finishPairing(
        permission: DevicePermission,
        remember: Bool,
        transcript: Data,
        sessionKey: Data,
        now: UInt64
    ) -> HostSessionOutput {
        let trusted = remember && store.isAvailable
        self.permission = permission
        guard let deviceId, let devicePub else {
            return fail(.authFailed, log: "accept encode failed", now: now)
        }
        var effectiveTrusted = trusted
        if trusted {
            do {
                let prior = try? store.get(deviceId: deviceId)
                let priorMode = prior?.displayMode ?? DisplayModePolicy.defaultMode
                try store.upsert(TrustRecord(
                    deviceId: deviceId,
                    devicePub: devicePub,
                    name: deviceName,
                    permission: permission,
                    createdAt: now,
                    displayMode: priorMode
                ))
                displayMode = priorMode
                if let prior, prior.permission != permission {
                    trustChanges.notify(.permissionChanged(
                        deviceId: deviceId,
                        from: prior.permission,
                        to: permission
                    ))
                }
            } catch TrustedStoreError.capacityReached {
                effectiveTrusted = false
            } catch {
                effectiveTrusted = false
            }
        }
        let finalMac = PairingCrypto.acceptMAC(
            crypto: crypto,
            sessionKey: sessionKey,
            transcript: transcript,
            permission: permission,
            trusted: effectiveTrusted
        )
        let finalHostMsg = PairingCrypto.hostSigMessage(
            transcript: transcript,
            permission: permission,
            trusted: effectiveTrusted
        )
        guard let finalHostSig = try? crypto.sign(
            privateKey: identity.privateKey,
            message: finalHostMsg
        ) else {
            return fail(.authFailed, log: "accept sign failed", now: now)
        }
        let finalAccept = AuthFrames.Accept(
            mac: finalMac,
            hostSig: finalHostSig,
            permission: permission,
            trusted: effectiveTrusted
        )
        guard let acceptPayload = finalAccept.encode() else {
            return fail(.authFailed, log: "accept encode failed", now: now)
        }
        trustOnAccept = effectiveTrusted
        policy.clearPending(session: sessionToken)
        policy.closeWindow()
        policy.recordSuccess(keys: lockoutKeys())
        state = .acceptSent
        fromTrustedReconnect = false
        var output = HostSessionOutput(
            framesToSend: [
                AuthFrames.encode(
                    AuthFrames.Frame(type: .accept, payload: acceptPayload)
                )
            ],
            events: [
                .securityLog(
                    "pairing approved \(deviceName) \(remoteAddress) " +
                    "permission=\(permission) trusted=\(effectiveTrusted)"
                )
            ]
        )
        output.merge(enterAuthenticated(trusted: effectiveTrusted, now: now))
        return output
    }

    private func enterAuthenticated(trusted: Bool, now: UInt64) -> HostSessionOutput {
        guard hello != nil, let reply = negotiatedReply else {
            return fail(.authFailed, log: "missing hello", now: now)
        }
        guard let sessionKey else {
            return fail(.authFailed, log: "missing session key for crypto", now: now)
        }
        guard let transcript else {
            return fail(.authFailed, log: "missing transcript for crypto", now: now)
        }
        pendingAuthTrusted = trusted
        hackReply = reply
        markAuthComplete()
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: sessionKey,
            transcript: transcript
        )
        return installCryptoAndSendConfirm(
            kRoot: kRoot,
            log: "CRYPTO_ON sent (first-pair) \(deviceName)",
            now: now
        )
    }

    private func beginTrustedKeyExchange(trusted: Bool, now: UInt64) -> HostSessionOutput {
        guard hello != nil, negotiatedReply != nil else {
            return fail(.authFailed, log: "missing hello", now: now)
        }
        guard let nonceC, let nonceH, let deviceId else {
            return fail(.authFailed, log: "missing reconnect transcript", now: now)
        }
        pendingAuthTrusted = trusted
        hackReply = negotiatedReply
        markAuthComplete()
        let ephPriv = crypto.generatePrivateKey()
        guard let ephPub = try? crypto.publicKey(privateKey: ephPriv) else {
            return fail(.authFailed, log: "transport eph failed", now: now)
        }
        let offerMessage = PairingCrypto.keyOfferMessage(
            nonceC: nonceC,
            nonceH: nonceH,
            deviceId: deviceId,
            hostId: identity.hostId,
            ephH: ephPub
        )
        guard let hostSig = try? crypto.sign(
            privateKey: identity.privateKey,
            message: offerMessage
        ) else {
            return fail(.authFailed, log: "KEY_OFFER sign failed", now: now)
        }
        transportEphHPriv = ephPriv
        transportEphHPub = ephPub
        state = .awaitingKeyConfirm
        let ok = AuthFrames.AuthOk(permission: permission, trusted: trusted)
        let offer = TransportFrames.KeyOffer(ephH: ephPub, hostSig: hostSig)
        guard let offerPayload = offer.encode() else {
            return fail(.authFailed, log: "KEY_OFFER encode failed", now: now)
        }
        return HostSessionOutput(
            framesToSend: [
                AuthFrames.encode(
                    AuthFrames.Frame(type: .authOk, payload: ok.encode())
                ),
                AuthFrames.encode(
                    AuthFrames.Frame(type: .keyOffer, payload: offerPayload)
                )
            ],
            events: [
                .securityLog("KEY_OFFER sent \(deviceName)")
            ]
        )
    }

    private func handleKeyConfirm(now: UInt64) -> HostSessionOutput {
        switch nextDautFrame() {
        case .needMore:
            return .empty
        case .malformed:
            return fail(
                .authFailed,
                log: "malformed DAUT during KEY_CONFIRM from \(remoteAddress)",
                now: now
            )
        case .frame(let frame):
            guard frame.type == .keyConfirm,
                  let confirm = TransportFrames.KeyConfirm.decode(frame.payload),
                  let ephPriv = transportEphHPriv,
                  let ephHPub = transportEphHPub,
                  let nonceC,
                  let nonceH,
                  let deviceId,
                  let devicePub else {
                return fail(.authFailed, log: "bad KEY_CONFIRM", now: now)
            }
            let confirmMessage = PairingCrypto.keyConfirmMessage(
                nonceC: nonceC,
                nonceH: nonceH,
                deviceId: deviceId,
                hostId: identity.hostId,
                ephH: ephHPub,
                ephC: confirm.ephC
            )
            guard crypto.verify(
                publicKey: devicePub,
                message: confirmMessage,
                signature: confirm.deviceSig
            ) else {
                return fail(.authFailed, log: "KEY_CONFIRM signature", now: now)
            }
            guard let sharedZ = try? crypto.sharedSecret(
                privateKey: ephPriv,
                peerPublicKey: confirm.ephC
            ) else {
                return fail(.authFailed, log: "reconnect ECDH failed", now: now)
            }
            let kRoot = TransportCrypto.rootFromReconnectEcdh(
                crypto: crypto,
                sharedZ: sharedZ,
                nonceC: nonceC,
                nonceH: nonceH,
                deviceId: deviceId,
                hostId: identity.hostId
            )
            transportEphHPriv = nil
            transportEphHPub = nil
            return installCryptoAndSendConfirm(
                kRoot: kRoot,
                log: "CRYPTO_ON sent (trusted) \(deviceName)",
                now: now
            )
        }
    }

    private func installCryptoAndSendConfirm(
        kRoot: Data,
        log: String,
        now: UInt64
    ) -> HostSessionOutput {
        _ = now
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let confirm = TransportCrypto.confirmKeys(crypto: crypto, kRoot: kRoot)
        sessionCrypto = SessionCryptoState(
            schedule: schedule,
            aead: aead,
            roleIsHost: true,
            confirmKeys: confirm
        )
        state = .awaitingCryptoAck
        let plain = TransportFrames.CryptoOn(role: TransportFrames.roleHost).plaintext()
        guard let sealed = try? sessionCrypto?.sealConfirm(plaintext: plain) else {
            return fail(.authFailed, log: "CRYPTO_ON seal failed", now: now)
        }
        return HostSessionOutput(
            framesToSend: [
                AuthFrames.encode(
                    AuthFrames.Frame(type: .cryptoOn, payload: sealed)
                )
            ],
            events: [.securityLog(log)]
        )
    }

    private func handleCryptoAck(now: UInt64) -> HostSessionOutput {
        switch nextDautFrame() {
        case .needMore:
            return .empty
        case .malformed:
            return fail(
                .authFailed,
                log: "malformed DAUT during CRYPTO_ON from \(remoteAddress)",
                now: now
            )
        case .frame(let frame):
            guard frame.type == .cryptoOn,
                  let sessionCrypto else {
                return fail(.authFailed, log: "bad CRYPTO_ON", now: now)
            }
            guard let opened = try? sessionCrypto.openConfirm(blob: frame.payload),
                  let on = TransportFrames.CryptoOn.decodePlaintext(opened) else {
                return fail(.authFailed, log: "CRYPTO_ON open failed", now: now)
            }
            let expected = TransportFrames.CryptoOn(
                suiteId: TransportFrames.suiteChaCha,
                role: TransportFrames.roleDevice
            ).plaintext()
            guard PairingCrypto.constantTimeEqual(opened, expected) else {
                _ = on
                return fail(.authFailed, log: "CRYPTO_ON confirm mismatch", now: now)
            }
            return finishCryptoAndStream(now: now)
        }
    }

    private func finishCryptoAndStream(now: UInt64) -> HostSessionOutput {
        guard let hello, let reply = hackReply ?? negotiatedReply else {
            return fail(.authFailed, log: "missing hack reply", now: 0)
        }
        state = .streaming
        // HACK (and optional CAPS) count as outbound for keepalive idle (FR-020-20).
        noteOutbound(now: now)
        let trigger: AutoStartTrigger = fromTrustedReconnect
            ? .trustedReconnect
            : .codeOrQrApproved
        let controlOutput = startControlChannel(hello: hello)
        return HostSessionOutput(
            framesToSend: [Handshake.encodeReply(reply)] + controlOutput.framesToSend,
            events: [
                .authenticated(
                    hello: hello,
                    reply: reply,
                    permission: permission,
                    deviceId: deviceId ?? Data(),
                    name: deviceName,
                    trusted: pendingAuthTrusted,
                    trigger: trigger
                ),
                .securityLog("transport crypto on \(deviceName)")
            ]
        )
    }

    private func handleStreamingBytes() -> HostSessionOutput {
        var output = HostSessionOutput()
        guard let sessionCrypto else {
            return failCrypto(log: "streaming without crypto")
        }
        while true {
            if buffer.count >= 4 {
                let magic = readMagic(buffer)
                if magic == AuthFrames.magic {
                    switch AuthFrames.decode(buffer) {
                    case .needMore:
                        return output
                    case .reject:
                        return fail(
                            .authFailed,
                            log: "bad DAUT while streaming",
                            now: 0
                        )
                    case .frame(let frame, let consumed):
                        buffer.removeFirst(consumed)
                        if frame.type == .abort {
                            // Decision 5: cleartext ABORT after CRYPTO_ON is rejected.
                            guard let sealed = EncryptedRecord.decodeSealedDautPayload(
                                frame.payload
                            ) else {
                                return failCrypto(log: "cleartext ABORT after CRYPTO_ON")
                            }
                            do {
                                _ = try sessionCrypto.open(
                                    kind: .control,
                                    nonce: sealed.nonce,
                                    ciphertextAndTag: sealed.ciphertextAndTag,
                                    dautType: frame.type.rawValue
                                )
                            } catch {
                                return failCrypto(log: "abort open failed")
                            }
                            return disconnect(reason: .disconnectedByMac)
                        }
                        guard let sealed = EncryptedRecord.decodeSealedDautPayload(
                            frame.payload
                        ) else {
                            return failCrypto(log: "cleartext control after CRYPTO_ON")
                        }
                        do {
                            _ = try sessionCrypto.open(
                                kind: .control,
                                nonce: sealed.nonce,
                                ciphertextAndTag: sealed.ciphertextAndTag,
                                dautType: frame.type.rawValue
                            )
                        } catch {
                            return failCrypto(log: "control open failed")
                        }
                        continue
                    }
                }
                if magic == ControlRecord.magic {
                    guard let controlDispatcher else {
                        return failCrypto(log: "CTRL without control gate")
                    }
                    switch ControlRecord.decode(buffer) {
                    case .needMore:
                        return output
                    case .reject:
                        return failCrypto(log: "bad CTRL")
                    case .record(let nonce, let ct, let consumed):
                        buffer.removeFirst(consumed)
                        guard let plain = try? sessionCrypto.open(
                            kind: .ctrl,
                            nonce: nonce,
                            ciphertextAndTag: ct
                        ) else {
                            return failCrypto(log: "ctrl open failed")
                        }
                        controlDispatcher.receive(plain)
                        let sealed = pumpControl()
                        output.merge(sealed)
                        if sealed.closeConnection { return output }
                        continue
                    }
                }
                if magic == EncryptedRecord.etchMagic {
                    switch EncryptedRecord.decode(buffer) {
                    case .needMore:
                        return output
                    case .reject:
                        return failCrypto(log: "bad ETCH")
                    case .touch(let nonce, let ct, let consumed):
                        buffer.removeFirst(consumed)
                        do {
                            let plain = try sessionCrypto.open(
                                kind: .touch,
                                nonce: nonce,
                                ciphertextAndTag: ct
                            )
                            let parsed = TouchPackets.parse(plain)
                            let allowed = InputGate.filter(
                                parsed.events,
                                permission: permission
                            )
                            output.touches.append(contentsOf: allowed)
                        } catch {
                            return failCrypto(log: "touch open failed")
                        }
                        continue
                    case .video:
                        return failCrypto(log: "unexpected VIDF inbound")
                    }
                }
                // Cleartext 13-byte touch after CRYPTO_ON is rejected (FR-002).
                if buffer.count >= TouchPackets.size {
                    return failCrypto(log: "cleartext touch after CRYPTO_ON")
                }
            }
            break
        }
        return output
    }

    private func startControlChannel(hello: HelloMessage) -> HostSessionOutput {
        guard CapabilityGate.helloControlRevision(hello) != nil else { return .empty }
        for handler in controlHandlers {
            if let fileHandler = handler as? FileTransferHandler {
                fileHandler.deviceLabel = deviceName
            }
        }
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: deviceId ?? Data(),
            permission: permission,
            registry: controlRegistry,
            handlers: controlHandlers,
            clock: controlClock
        )
        controlDispatcher = dispatcher
        let accounting = linkAccounting
        let clock = controlClock
        dispatcher.linkHealthProvider = { ControlLinkHealth(accounting: accounting, now: clock()) }
        dispatcher.start()
        lastControlState = dispatcher.channelState
        return pumpControl()
    }

    /// Seal at dequeue: the single place `CTRL` records take a send counter.
    private func pumpControl() -> HostSessionOutput {
        guard let controlDispatcher, let sessionCrypto else { return .empty }
        var output = HostSessionOutput()
        let now = controlClock()
        enqueueControl(controlDispatcher.drainOutbound(), now: now)
        let turn = bulkTurn(now: now)
        while let next = controlScheduler.dequeue(
            now: now,
            health: ControlLinkHealth(accounting: linkAccounting, now: now),
            bulkTurn: turn
        ) {
            guard let sealed = try? sessionCrypto.seal(kind: .ctrl, plaintext: next.payload) else {
                return failCrypto(log: "ctrl seal failed")
            }
            let frame = ControlRecord.encode(
                nonce: sealed.nonce,
                ciphertextAndTag: sealed.ciphertextAndTag
            )
            let isBulk = next.sendClass == .bulk
            let token = linkAccounting.didHandOff(bytes: frame.count, kind: isBulk ? .bulk : .other, now: now)
            if isBulk { bulkTokens.insert(token) }
            output.completions[output.framesToSend.count] = token
            output.framesToSend.append(frame)
        }
        let current = controlDispatcher.channelState
        if current != lastControlState {
            lastControlState = current
            switch current {
            case .ready, .failed: output.events.append(.controlStateChanged(current))
            case .off, .awaitPeerCaps: break
            }
        }
        return output
    }

    private func enqueueControl(_ messages: [ControlMessage], now: Int) {
        guard let controlDispatcher else { return }
        for message in messages {
            let payload = message.encode()
            nextScheduledId += 1
            controlScheduler.enqueue(ScheduledSend(
                id: nextScheduledId,
                sendClass: controlDispatcher.sendClass(for: message),
                byteCount: payload.count + TransportCrypto.overhead + 8,
                enqueuedAt: now,
                payload: payload
            ))
        }
    }

    private func bulkTurn(now: Int) -> (() -> Bool)? {
        guard let bulkArbiter, let arbiterSession else { return nil }
        return { bulkArbiter.acquire(session: arbiterSession, now: now) }
    }

    /// A tracked send (from `completions` or `trackVideoSend`) was confirmed by the socket.
    public func sendDidComplete(token: UInt64) -> HostSessionOutput {
        linkAccounting.didConfirm(token)
        if bulkTokens.remove(token) != nil, let arbiterSession {
            bulkArbiter?.release(session: arbiterSession)
        }
        guard state == .streaming else { return .empty }
        return pumpControl()
    }

    /// Records a sealed video packet handed to the socket; pair with `sendDidComplete`.
    public func trackVideoSend(bytes: Int) -> UInt64 {
        // controlClock is ms; convert to ns for keepalive idle tracking.
        noteOutbound(now: UInt64(controlClock()) &* 1_000_000)
        return linkAccounting.didHandOff(bytes: bytes, kind: .video, now: controlClock())
    }

    private func encodeControlFrame(
        type: AuthFrames.FrameType,
        plaintext: Data
    ) -> Data? {
        if let sessionCrypto {
            do {
                let sealed = try sessionCrypto.seal(
                    kind: .control,
                    plaintext: plaintext,
                    dautType: type.rawValue
                )
                let payload = EncryptedRecord.encodeSealedDautPayload(
                    nonce: sealed.nonce,
                    ciphertextAndTag: sealed.ciphertextAndTag
                )
                return AuthFrames.encode(AuthFrames.Frame(type: type, payload: payload))
            } catch {
                return nil
            }
        }
        return AuthFrames.encode(AuthFrames.Frame(type: type, payload: plaintext))
    }

    private func failCrypto(log: String) -> HostSessionOutput {
        controlDispatcher?.sessionWillClose(.cryptoFailure)
        sessionCrypto?.zeroize()
        sessionCrypto = nil
        return failCloseHerr(code: AuthFrames.HerrCode.authFailed.rawValue, log: log, now: 0)
    }

    private func tickTimeout(now: UInt64) -> HostSessionOutput {
        if state == .awaitingHostDecision,
           let deadline = pendingDeadline,
           now >= deadline {
            if incoming.visiblePrompt?.sessionToken == sessionToken {
                _ = incoming.timeoutVisible(now: now)
                return fail(
                    .pairingExpired,
                    log: "incoming prompt timed out \(deviceName) \(remoteAddress)",
                    now: now
                )
            }
            // Queued (not visible): 90 s wait → busy, do not touch visible.
            incoming.remove(sessionToken: sessionToken, now: now)
            return fail(
                .busy,
                log: "incoming queue wait expired \(deviceName) \(remoteAddress)",
                now: now
            )
        }
        // Pairing code / offer TTL is independent of the pre-auth budget.
        if state == .pendingApproval || state == .offered,
           let deadline = pendingDeadline,
           now >= deadline {
            policy.clearPending(session: sessionToken)
            return fail(
                .pairingExpired,
                log: "pairing expired for \(deviceName) \(remoteAddress)",
                now: now
            )
        }
        // Pre-auth covers HELLO + IDENT [+ PROOF] only (not user code entry).
        switch state {
        case .awaitHello, .awaitIdent, .challenged:
            let elapsed = now &- startedAt
            if elapsed >= limits.preAuthTimeoutSeconds * 1_000_000_000 {
                return fail(
                    .authFailed,
                    log: "pre-auth timeout \(remoteAddress)",
                    now: now
                )
            }
        default:
            break
        }
        return .empty
    }

    private func handleAwaitingHostDecisionBytes(now: UInt64) -> HostSessionOutput {
        while true {
            switch nextDautFrame() {
            case .needMore:
                return .empty
            case .malformed:
                incoming.remove(sessionToken: sessionToken, now: now)
                return fail(
                    .authFailed,
                    log: "malformed DAUT while awaiting decision from \(remoteAddress)",
                    now: now
                )
            case .frame(let frame):
                if frame.type == .abort {
                    incoming.remove(sessionToken: sessionToken, now: now)
                    return disconnect(reason: .disconnectedByMac)
                }
                // No OFFER yet — unexpected DAUT ⇒ auth failed.
                incoming.remove(sessionToken: sessionToken, now: now)
                return fail(
                    .authFailed,
                    log: "unexpected DAUT while awaiting decision",
                    now: now
                )
            }
        }
    }

    private func handlePendingApprovalBytes(now: UInt64) -> HostSessionOutput {
        while true {
            switch nextDautFrame() {
            case .needMore:
                return .empty
            case .malformed:
                return fail(
                    .authFailed,
                    log: "malformed DAUT while pending from \(remoteAddress)",
                    now: now
                )
            case .frame(let frame):
                if frame.type == .abort {
                    return disconnect(reason: .disconnectedByMac)
                }
                if frame.type == .qrProof {
                    return handleQrProof(frame, now: now)
                }
                // Ignore unexpected control frames while waiting for code.
                continue
            }
        }
    }

    private func handleQrProof(
        _ frame: AuthFrames.Frame,
        now: UInt64
    ) -> HostSessionOutput {
        guard let qrProof = AuthFrames.QrProof.decode(frame.payload),
              let transcript,
              let sessionKey,
              let nonceC,
              let nonceH,
              let deviceId,
              let qrStore = qrSessions else {
            return fail(.authFailed, log: "QR_PROOF in wrong state", now: now)
        }
        // Verify HMAC against a peeked token; commit only on success (FR-085).
        switch qrStore.peekToken(qid: qrProof.qid, now: now) {
        case .expired:
            return fail(
                .qrExpired,
                log: "QR expired \(deviceName) \(remoteAddress)",
                now: now
            )
        case .invalid:
            policy.recordAuthFailure(key: remoteAddress, now: now)
            return fail(
                .qrInvalid,
                log: "QR invalid \(deviceName) \(remoteAddress)",
                now: now
            )
        case .ok(let token):
            let key = PairingCrypto.qrKey(
                crypto: crypto,
                qrToken: token,
                nonceC: nonceC,
                nonceH: nonceH
            )
            let expected = PairingCrypto.qrProof(
                crypto: crypto,
                qrKey: key,
                transcript: transcript,
                qid: qrProof.qid,
                deviceId: deviceId
            )
            guard PairingCrypto.constantTimeEqual(expected, qrProof.proof) else {
                policy.recordAuthFailure(key: remoteAddress, now: now)
                return fail(
                    .qrInvalid,
                    log: "QR proof mismatch \(deviceName) \(remoteAddress)",
                    now: now
                )
            }
            qrStore.commit(qid: qrProof.qid)
            incoming.recordApproved(address: remoteAddress, deviceId: deviceId)
            // Live panel toggles (permission / Remember / auto-start).
            return finishPairing(
                permission: qrApprovalPermission,
                remember: qrApprovalRemember,
                transcript: transcript,
                sessionKey: sessionKey,
                now: now
            )
        }
    }

    private func nextDautFrame() -> NextDaut {
        switch AuthFrames.decode(buffer) {
        case .needMore:
            return .needMore
        case .reject:
            buffer.removeAll()
            return .malformed
        case .frame(let frame, let consumed):
            buffer.removeFirst(consumed)
            return .frame(frame)
        }
    }

    private func fail(
        _ code: AuthFrames.HerrCode,
        log: String,
        now: UInt64
    ) -> HostSessionOutput {
        failCloseHerr(code: code.rawValue, log: log, now: now)
    }

    private func failCloseHerr(code: UInt16, log: String, now: UInt64) -> HostSessionOutput {
        _ = now
        policy.clearPending(session: sessionToken)
        markClosed()
        return HostSessionOutput(
            framesToSend: [
                Handshake.encodeReply(.error(code: code))
            ],
            events: [
                .securityLog(log),
                .closed(reason: "herr \(code)")
            ],
            closeConnection: true
        )
    }

    private func markClosed() {
        if countedAsUnauth {
            releaseUnauth(remoteAddress)
            countedAsUnauth = false
        }
        sessionCrypto?.zeroize()
        sessionCrypto = nil
        state = .closed
        controlDispatcher?.sessionDidClose()
        if let arbiterSession { bulkArbiter?.unregister(arbiterSession) }
    }

    /// Spec 015 — sealed DISPLAY_MODE notify for NetworkServer after crypto on.
    public func sealedDisplayModeNotify() -> Data? {
        encodeControlFrame(
            type: .displayMode,
            plaintext: Data([displayMode.rawValue])
        )
    }

    private func markAuthComplete() {
        if countedAsUnauth {
            releaseUnauth(remoteAddress)
            countedAsUnauth = false
        }
    }

    private func lockoutKeys() -> [String] {
        var keys = [remoteAddress]
        if let deviceId {
            keys.append(deviceId.map { String(format: "%02x", $0) }.joined())
        }
        return keys
    }

    private func readMagic(_ data: Data) -> UInt32 {
        let bytes = [UInt8](data.prefix(4))
        guard bytes.count == 4 else { return 0 }
        return (UInt32(bytes[0]) << 24)
            | (UInt32(bytes[1]) << 16)
            | (UInt32(bytes[2]) << 8)
            | UInt32(bytes[3])
    }
}

private extension AuthFrames.SessionEndReason {
    var controlCloseReason: ControlCloseReason {
        switch self {
        case .trustRevoked: return .revoked
        case .disconnectedByMac, .macQuitting: return .userDisconnect
        }
    }
}
// swiftlint:enable file_length type_body_length function_body_length cyclomatic_complexity
