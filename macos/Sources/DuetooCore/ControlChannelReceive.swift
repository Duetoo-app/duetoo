import Foundation

// MARK: - Inbound path

extension ControlChannel {
    /// Feeds one decrypted `CTRL` plaintext.
    public func receive(_ plaintext: Data, now: Int) {
        guard state != .off, !isFailed else { return }
        switch ControlMessage.decode(plaintext) {
        case .malformed:
            reject(ControlErrorCode.badMessage, refCapability: 0, refType: 0, now: now)
        case .unsupportedRevision:
            rejectRevision(now: now)
        case .message(let message):
            receive(message, now: now)
        }
    }

    /// The handler did not know `message.messageType` (Spec 029 section 2.8).
    public func rejectUnsupportedType(_ message: ControlMessage) {
        let opened = message.streamId != 0 && message.streamId == lastOpenedStream
        guard opened || message.flags.contains(.mustUnderstand) else { return }
        sendError(
            ControlErrorCode.unsupportedType,
            ref: message,
            streamId: message.streamId
        )
    }

    var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    private func receive(_ message: ControlMessage, now: Int) {
        guard withinRate(message, now: now) else { return }
        if state == .awaitPeerCaps && !isCaps(message) {
            reject(ControlErrorCode.badMessage, ref: message, now: now)
        } else if message.capabilityId == ControlCapabilityId.core {
            receiveCore(message, now: now)
        } else {
            receiveFeature(message, now: now)
        }
    }

    private func isCaps(_ message: ControlMessage) -> Bool {
        message.capabilityId == ControlCapabilityId.core
            && message.messageType == CoreMessageType.caps
    }

    private func withinRate(_ message: ControlMessage, now: Int) -> Bool {
        let exempt = message.flags.contains(.flowControlled)
            || (message.capabilityId == ControlCapabilityId.core
                && message.messageType == CoreMessageType.credit)
        guard !exempt, !bucket.take(now: now) else { return true }
        let quiet = lastRateErrorAt.map { now - $0 >= config.rateErrorIntervalMs } ?? true
        if quiet {
            lastRateErrorAt = now
            sendError(ControlErrorCode.rateLimited, ref: message, streamId: 0)
        }
        recordViolation(now: now)
        return false
    }

    // MARK: Core messages

    private func receiveCore(_ message: ControlMessage, now: Int) {
        switch message.messageType {
        case CoreMessageType.caps: receiveCaps(message, now: now)
        case CoreMessageType.ping: receivePing(message, now: now)
        case CoreMessageType.pong: receivePong(message, now: now)
        case CoreMessageType.error: receiveError(message, now: now)
        case CoreMessageType.credit: receiveCredit(message, now: now)
        case CoreMessageType.streamReset: receiveReset(message, now: now)
        case CoreMessageType.streamClose: receiveClose(message, now: now)
        default:
            sendError(ControlErrorCode.unsupportedType, ref: message, streamId: 0)
        }
    }

    private func receivePing(_ message: ControlMessage, now: Int) {
        guard let token = ControlCoreBody.token(message.body) else {
            return reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
        actions.append(.send(.pong(token: token)))
    }

    private func receivePong(_ message: ControlMessage, now: Int) {
        guard let token = ControlCoreBody.token(message.body) else {
            return reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
        actions.append(.pong(token))
    }

    private func receiveError(_ message: ControlMessage, now: Int) {
        guard let body = ControlErrorBody.decode(message.body) else {
            return reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
        actions.append(.peerError(body, streamId: message.streamId))
        if message.streamId != 0 {
            resetFromPeer(message.streamId, code: body.code, now: now)
        }
    }

    private func receiveReset(_ message: ControlMessage, now: Int) {
        guard let code = ControlCoreBody.code(message.body) else {
            return reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
        resetFromPeer(message.streamId, code: code, now: now)
    }

    private func receiveClose(_ message: ControlMessage, now: Int) {
        let id = message.streamId
        guard id != 0 else { return }
        if var stream = streams[id] {
            guard stream.remoteOpen else { return }
            stream.remoteOpen = false
            stream.remoteClosedAt = now
            streams[id] = stream
            removeIfFinished(id)
        } else if !isClosedId(id) {
            reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
    }

    private func receiveCaps(_ message: ControlMessage, now: Int) {
        guard state == .awaitPeerCaps, let peer = CapsMessage.decode(message.body) else {
            return reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
        switch CapabilityNegotiator.negotiate(local: localCaps, peer: peer) {
        case .failure(.coreMissing): fail(.coreMissing)
        case .failure(.coreParams): fail(.coreParams)
        case .success(let result): becomeReady(result)
        }
    }

    private func becomeReady(_ result: ControlNegotiation) {
        negotiation = result
        peerCore = result.peerCore
        connectionSend = CreditWindow(peerCore.connectionWindow)
        connectionReceive = CreditWindow(localParams.connectionWindow)
        if side == .device { sendCaps() }
        state = .ready
        actions.append(.negotiated(result))
        actions.append(.stateChanged(.ready))
    }

    // MARK: Stream-level core messages

    private func receiveCredit(_ message: ControlMessage, now: Int) {
        guard let bytes = ControlCoreBody.credit(message.body) else {
            return reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
        let id = message.streamId
        if id == 0 {
            if !connectionSend.grow(bytes) { reject(ControlErrorCode.flowControlViolation, ref: message, now: now) }
        } else if var stream = streams[id] {
            if stream.sendWindow.grow(bytes) {
                streams[id] = stream
            } else {
                reject(ControlErrorCode.flowControlViolation, ref: message, streamId: id, now: now)
            }
        } else if !isClosedId(id) {
            reject(ControlErrorCode.flowControlViolation, ref: message, now: now)
        }
    }

    func resetFromPeer(_ id: UInt32, code: UInt16, now: Int) {
        if let stream = streams[id] {
            removeStream(id, stream: stream, code: code, origin: .remote)
        } else if !isClosedId(id) {
            reject(
                ControlErrorCode.badMessage,
                refCapability: ControlCapabilityId.core,
                refType: CoreMessageType.streamReset,
                now: now
            )
        }
    }

    // MARK: Feature messages

    private func receiveFeature(_ message: ControlMessage, now: Int) {
        guard let capability = negotiation?.capabilities[message.capabilityId],
              capability.isUsable else {
            return rejectUnsupportedCapability(message)
        }
        guard hasValidShape(message, now: now) else { return }
        if message.streamId == 0 {
            deliverOrDeny(message, capability: capability, opening: true, now: now)
        } else {
            receiveOnStream(message, capability: capability, now: now)
        }
    }

    private func hasValidShape(_ message: ControlMessage, now: Int) -> Bool {
        let flow = message.flags.contains(.flowControlled)
        if flow && message.streamId == 0 {
            reject(ControlErrorCode.badMessage, ref: message, now: now)
            return false
        }
        if !flow && message.body.count > config.maxNonFlowBody {
            reject(ControlErrorCode.tooLarge, ref: message, streamId: message.streamId, now: now)
            return false
        }
        return true
    }

    private func rejectUnsupportedCapability(_ message: ControlMessage) {
        let opens = message.streamId != 0 && isNewPeerStream(message.streamId)
        guard opens || message.flags.contains(.mustUnderstand) else { return }
        sendError(
            ControlErrorCode.unsupportedCapability,
            ref: message,
            streamId: message.streamId
        )
    }

    /// Role and policy gate for a message that originates traffic.
    private func deliverOrDeny(
        _ message: ControlMessage,
        capability: NegotiatedCapability,
        opening: Bool,
        now: Int
    ) {
        guard capability.canReceive, policyAllows(message.capabilityId, .inbound) else {
            return deny(message, now: now)
        }
        actions.append(.deliver(message))
    }

    func deny(_ message: ControlMessage, now: Int) {
        sendError(ControlErrorCode.notPermitted, ref: message, streamId: message.streamId)
        let window = now - config.deniedWindowMs
        var recent = (denials[message.capabilityId] ?? []).filter { $0 > window }
        recent.append(now)
        denials[message.capabilityId] = recent
        if recent.count > config.deniedLimit { recordViolation(now: now) }
    }

    // MARK: Violations

    func reject(
        _ code: UInt16,
        ref message: ControlMessage,
        streamId: UInt32 = 0,
        now: Int
    ) {
        reject(
            code,
            refCapability: message.capabilityId,
            refType: message.messageType,
            streamId: streamId,
            now: now
        )
    }

    func reject(
        _ code: UInt16,
        refCapability: UInt16,
        refType: UInt16,
        streamId: UInt32 = 0,
        now: Int
    ) {
        sendError(code, refCapability: refCapability, refType: refType, streamId: streamId)
        recordViolation(now: now)
    }

    private func rejectRevision(now: Int) {
        if !sentRevisionError {
            sentRevisionError = true
            sendError(
                ControlErrorCode.unsupportedRevision,
                refCapability: 0,
                refType: 0,
                streamId: 0
            )
        }
        recordViolation(now: now)
    }

    func recordViolation(now: Int) {
        pruneViolations(now: now)
        violations.append(now)
        guard violations.count >= config.violationLimit else { return }
        sendError(
            ControlErrorCode.resourceUnavailable,
            refCapability: ControlCapabilityId.core,
            refType: CoreMessageType.error,
            streamId: 0
        )
        for id in streams.keys.sorted() {
            if let stream = streams[id] {
                removeStream(
                    id,
                    stream: stream,
                    code: ControlErrorCode.resourceUnavailable,
                    origin: .local
                )
            }
        }
        fail(.violations)
    }

    func pruneViolations(now: Int) {
        let cutoff = now - config.violationWindowMs
        violations.removeAll { $0 <= cutoff }
    }
}
