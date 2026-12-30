import Foundation

// MARK: - Stream table and outbound path

extension ControlChannel {
    var openPeerStreams: Int {
        streams.values.filter { !$0.openedLocally && $0.slotHeld }.count
    }

    var openLocalStreams: Int {
        streams.values.filter { $0.openedLocally && $0.slotHeld }.count
    }

    func isPeerParity(_ id: UInt32) -> Bool {
        side == .host ? ControlStreamId.isDeviceInitiated(id) : ControlStreamId.isHostInitiated(id)
    }

    func isNewPeerStream(_ id: UInt32) -> Bool {
        isPeerParity(id) && id > highestPeerId
    }

    /// An id that is not in the table but was already used is a closed stream.
    func isClosedId(_ id: UInt32) -> Bool {
        isPeerParity(id) ? id <= highestPeerId : id <= highestLocalSent
    }

    func removeIfFinished(_ id: UInt32) {
        guard let stream = streams[id], !stream.slotHeld, stream.unread == 0 else { return }
        streams[id] = nil
    }

    func removeStream(
        _ id: UInt32,
        stream: ControlStream,
        code: UInt16,
        origin: ControlStreamOrigin
    ) {
        streams[id] = nil
        actions.append(.streamReset(
            streamId: id,
            capabilityId: stream.capabilityId,
            code: code,
            origin: origin
        ))
        guard stream.unread > 0 else { return }
        _ = connectionReceive.grow(min(stream.unread, connectionReceive.headroom))
        actions.append(.send(.credit(streamId: 0, bytes: stream.unread)))
    }

    func sendError(_ code: UInt16, ref message: ControlMessage, streamId: UInt32) {
        sendError(
            code,
            refCapability: message.capabilityId,
            refType: message.messageType,
            streamId: streamId
        )
    }

    /// Sends `ERROR`; with a stream id it also resets that stream locally.
    func sendError(
        _ code: UInt16,
        refCapability: UInt16,
        refType: UInt16,
        streamId: UInt32
    ) {
        actions.append(.send(.error(
            code: code,
            refCapability: refCapability,
            refType: refType,
            streamId: streamId,
            detail: ""
        )))
        guard streamId != 0 else { return }
        if let stream = streams[streamId] {
            removeStream(streamId, stream: stream, code: code, origin: .local)
        } else if isNewPeerStream(streamId) {
            highestPeerId = streamId
        }
    }

    // MARK: Inbound stream traffic

    func receiveOnStream(
        _ message: ControlMessage,
        capability: NegotiatedCapability,
        now: Int
    ) {
        let id = message.streamId
        if let stream = streams[id] {
            receiveOnOpenStream(message, stream: stream, now: now)
        } else if isNewPeerStream(id) {
            openPeerStream(message, capability: capability, now: now)
        } else if isClosedId(id) {
            dropLate(message)
        } else {
            reject(ControlErrorCode.badMessage, ref: message, now: now)
        }
    }

    private func receiveOnOpenStream(_ message: ControlMessage, stream: ControlStream, now: Int) {
        let id = message.streamId
        if stream.capabilityId != message.capabilityId {
            reject(ControlErrorCode.badMessage, ref: message, streamId: id, now: now)
        } else if !stream.remoteOpen {
            reject(ControlErrorCode.streamClosed, ref: message, streamId: id, now: now)
        } else if !policyAllows(message.capabilityId, .inbound) {
            deny(message, now: now)
        } else {
            accept(message, now: now)
        }
    }

    private func openPeerStream(
        _ message: ControlMessage,
        capability: NegotiatedCapability,
        now: Int
    ) {
        let id = message.streamId
        guard capability.canReceive, policyAllows(message.capabilityId, .inbound) else {
            return deny(message, now: now)
        }
        guard openPeerStreams < Int(localParams.maxOpenStreams) else {
            return reject(ControlErrorCode.streamLimit, ref: message, streamId: id, now: now)
        }
        let window = CreditWindow(localParams.streamWindow)
        guard fitsReceiveWindows(message, stream: window) else {
            return reject(ControlErrorCode.flowControlViolation, ref: message, streamId: id, now: now)
        }
        highestPeerId = id
        lastOpenedStream = id
        streams[id] = ControlStream(
            capabilityId: message.capabilityId,
            realtime: message.flags.contains(.realtime),
            openedLocally: false,
            sendWindow: CreditWindow(peerCore.streamWindow),
            receiveWindow: window
        )
        accept(message, now: now)
    }

    private func fitsReceiveWindows(_ message: ControlMessage, stream: CreditWindow) -> Bool {
        guard message.flags.contains(.flowControlled) else { return true }
        let size = UInt32(message.body.count)
        return size <= stream.available && size <= connectionReceive.available
    }

    private func accept(_ message: ControlMessage, now: Int) {
        let id = message.streamId
        guard var stream = streams[id] else { return }
        guard fitsReceiveWindows(message, stream: stream.receiveWindow) else {
            return reject(ControlErrorCode.flowControlViolation, ref: message, streamId: id, now: now)
        }
        if message.flags.contains(.flowControlled) {
            let size = UInt32(message.body.count)
            _ = stream.receiveWindow.consume(size)
            _ = connectionReceive.consume(size)
            stream.unread += size
        }
        if message.flags.contains(.endStream) {
            stream.remoteOpen = false
            stream.remoteClosedAt = now
        }
        streams[id] = stream
        actions.append(.deliver(message))
        removeIfFinished(id)
    }

    private func dropLate(_ message: ControlMessage) {
        guard message.flags.contains(.flowControlled), !message.body.isEmpty else { return }
        actions.append(.send(.credit(streamId: 0, bytes: UInt32(message.body.count))))
    }

    // MARK: Outbound

    /// Queues a feature message. Never blocks, never seals (sealing is at dequeue).
    public func send(_ message: ControlMessage, now: Int) -> ControlSendResult {
        switch state {
        case .off, .awaitPeerCaps: return .unavailable(.notReady)
        case .failed: return .unavailable(.failed)
        case .ready: break
        }
        guard let capability = negotiation?.capabilities[message.capabilityId],
              capability.isUsable else { return .unavailable(.notNegotiated) }
        guard policyAllows(message.capabilityId, .outbound) else {
            return .unavailable(.notPermitted)
        }
        guard hasSendableShape(message) else { return .unavailable(.invalid) }
        let result = message.streamId == 0
            ? sendConnectionLevel(message, capability: capability)
            : sendOnStream(message, capability: capability)
        if result == .queued { actions.append(.send(message)) }
        return result
    }

    private func hasSendableShape(_ message: ControlMessage) -> Bool {
        let flow = message.flags.contains(.flowControlled)
        if message.body.count > ControlMessage.maxBody { return false }
        if flow { return message.streamId != 0 }
        return message.body.count <= config.maxNonFlowBody
    }

    private func sendConnectionLevel(
        _ message: ControlMessage,
        capability: NegotiatedCapability
    ) -> ControlSendResult {
        capability.canSend ? .queued : .unavailable(.notPermitted)
    }

    private func sendOnStream(
        _ message: ControlMessage,
        capability: NegotiatedCapability
    ) -> ControlSendResult {
        let id = message.streamId
        var stream: ControlStream
        if let existing = streams[id] {
            guard existing.capabilityId == message.capabilityId, existing.localOpen else {
                return .unavailable(.invalid)
            }
            stream = existing
        } else {
            switch makeLocalStream(message, capability: capability) {
            case .success(let created): stream = created
            case .failure(let reason): return .unavailable(reason)
            }
        }
        guard spendSendCredit(message, stream: &stream) else { return .unavailable(.noCredit) }
        highestLocalSent = max(highestLocalSent, id)
        if message.flags.contains(.endStream) { stream.localOpen = false }
        streams[id] = stream
        removeIfFinished(id)
        return .queued
    }

    private func makeLocalStream(
        _ message: ControlMessage,
        capability: NegotiatedCapability
    ) -> Result<ControlStream, ControlUnavailable> {
        let id = message.streamId
        let ours = side == .host
            ? ControlStreamId.isHostInitiated(id) : ControlStreamId.isDeviceInitiated(id)
        guard ours, id > highestLocalSent else { return .failure(.invalid) }
        guard capability.canSend else { return .failure(.notPermitted) }
        guard openLocalStreams < Int(peerCore.maxOpenStreams) else {
            return .failure(.streamLimit)
        }
        return .success(ControlStream(
            capabilityId: message.capabilityId,
            realtime: message.flags.contains(.realtime),
            openedLocally: true,
            sendWindow: CreditWindow(peerCore.streamWindow),
            receiveWindow: CreditWindow(localParams.streamWindow)
        ))
    }

    private func spendSendCredit(_ message: ControlMessage, stream: inout ControlStream) -> Bool {
        guard message.flags.contains(.flowControlled) else { return true }
        let size = UInt32(message.body.count)
        guard size <= stream.sendWindow.available, size <= connectionSend.available else {
            return false
        }
        _ = stream.sendWindow.consume(size)
        _ = connectionSend.consume(size)
        return true
    }

    // MARK: Stream control

    /// Half-closes the local direction with `STREAM_CLOSE`.
    public func closeStream(_ id: UInt32) {
        guard state == .ready, var stream = streams[id], stream.localOpen else { return }
        stream.localOpen = false
        streams[id] = stream
        actions.append(.send(.streamClose(streamId: id)))
        removeIfFinished(id)
    }

    /// Aborts a stream in both directions.
    public func resetStream(_ id: UInt32, code: UInt16) {
        guard let stream = streams[id] else { return }
        actions.append(.send(.streamReset(streamId: id, code: code)))
        removeStream(id, stream: stream, code: code, origin: .local)
    }

    /// Resets every open stream of one capability, lowest id first.
    public func resetStreams(capabilityId: UInt16, code: UInt16) {
        for id in streams.keys.sorted() where streams[id]?.capabilityId == capabilityId {
            resetStream(id, code: code)
        }
    }

    /// Resets every open stream, lowest id first.
    public func resetAllStreams(code: UInt16) {
        for id in streams.keys.sorted() { resetStream(id, code: code) }
    }

    // MARK: Credit

    /// The application consumed `bytes` of received data: return the credit.
    public func consumed(streamId: UInt32, bytes: UInt32) {
        guard var stream = streams[streamId] else { return }
        let amount = min(bytes, stream.unread, stream.receiveWindow.headroom, connectionReceive.headroom)
        guard amount > 0 else { return }
        stream.unread -= amount
        _ = stream.receiveWindow.grow(amount)
        _ = connectionReceive.grow(amount)
        streams[streamId] = stream
        actions.append(.send(.credit(streamId: streamId, bytes: amount)))
        actions.append(.send(.credit(streamId: 0, bytes: amount)))
        removeIfFinished(streamId)
    }

    /// Grows a receive window (stream 0 is the connection), capped at 2^31 - 1.
    public func grantCredit(streamId: UInt32, bytes: UInt32) {
        if streamId == 0 {
            let amount = min(bytes, connectionReceive.headroom)
            guard amount > 0 else { return }
            _ = connectionReceive.grow(amount)
            actions.append(.send(.credit(streamId: 0, bytes: amount)))
        } else if var stream = streams[streamId] {
            let amount = min(bytes, stream.receiveWindow.headroom)
            guard amount > 0 else { return }
            _ = stream.receiveWindow.grow(amount)
            streams[streamId] = stream
            actions.append(.send(.credit(streamId: streamId, bytes: amount)))
        }
    }
}
