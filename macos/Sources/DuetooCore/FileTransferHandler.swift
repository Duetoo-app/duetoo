import Foundation

// swiftlint:disable type_body_length
/// Registers capability `0x0010` with the 029 dispatcher (Spec 021).
public final class FileTransferHandler: ControlCapabilityHandler {
    public let descriptor: CapabilityDescriptor
    public private(set) var negotiated: NegotiatedCapability?
    public private(set) var peerParams = FileTransferParams.defaults
    public private(set) var receiver: FileTransferReceiver?
    public private(set) var sender: FileTransferSender?

    private let settings: FileTransferSettings
    private let sinkFactory: () -> FileSink
    private let hasherFactory: IncrementalHasherFactory
    private let freeSpace: FreeSpaceProbe
    private let prompter: ConsentPrompter
    private let journal: JournalStore
    private let videoHealth: VideoHealthSource
    /// Shown on the receiver consent prompt; set before CAPS negotiate when known.
    public var deviceLabel: String
    private var resumeNegotiated = false

    public init(
        settings: FileTransferSettings,
        sinkFactory: @escaping () -> FileSink,
        hasherFactory: IncrementalHasherFactory,
        freeSpace: FreeSpaceProbe,
        prompter: ConsentPrompter,
        journal: JournalStore,
        videoHealth: VideoHealthSource = AlwaysHealthyVideo(),
        deviceLabel: String = "Device",
        localParams: FileTransferParams = .defaults
    ) {
        self.settings = settings
        self.sinkFactory = sinkFactory
        self.hasherFactory = hasherFactory
        self.freeSpace = freeSpace
        self.prompter = prompter
        self.journal = journal
        self.videoHealth = videoHealth
        self.deviceLabel = deviceLabel
        self.descriptor = CapabilityDescriptor(
            id: ControlCapabilityId.fileTransfer,
            maxRevision: 1,
            roles: [.send, .receive],
            params: localParams.encode(),
            priority: .bulk
        )
    }

    public func sessionDidNegotiate(
        _ capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        negotiated = capability
        peerParams = FileTransferParams.decode(capability.peerParams)
        resumeNegotiated = FileTransferParams.defaults.resumeSupported
            && peerParams.resumeSupported
        receiver = FileTransferReceiver(
            deviceId: context.deviceId,
            peerParams: peerParams,
            resumeNegotiated: resumeNegotiated,
            sink: sinkFactory(),
            hasherFactory: hasherFactory,
            freeSpace: freeSpace,
            prompter: prompter,
            journal: journal,
            deviceLabel: deviceLabel
        )
    }

    public func handle(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        switch message.messageType {
        case FileTransferMessageType.offer,
             FileTransferMessageType.start,
             FileTransferMessageType.data,
             FileTransferMessageType.finish:
            guard let receiver else { return .handled }
            apply(receiver.handle(message, now: context.now), context: context)
            return .handled
        case FileTransferMessageType.accept,
             FileTransferMessageType.decline,
             FileTransferMessageType.result:
            guard let sender else { return .handled }
            applySender(sender.handle(message, now: context.now), context: context)
            syncSenderCredit(sender, context: context)
            return .handled
        default:
            return .unsupportedType
        }
    }

    public func streamDidReset(
        streamId: UInt32,
        code: UInt16,
        origin: ControlStreamOrigin
    ) {
        _ = origin
        if code == ControlErrorCode.cancelledByUser
            || code == ControlErrorCode.permissionRevoked {
            receiver?.forgetDevice()
        }
        if sender?.streamId == streamId {
            sender = nil
        }
    }

    public func stateDidChange(
        _ change: ControlStateChange,
        context: ControlHandlerContext
    ) {
        if case .policy(let allowed) = change, !allowed {
            if let streamId = sender?.streamId {
                context.resetStream(streamId, code: ControlErrorCode.permissionRevoked)
            }
            if let streamId = receiver?.active?.streamId {
                context.resetStream(streamId, code: ControlErrorCode.permissionRevoked)
            }
        }
        if case .channel(.failed) = change {
            receiver?.sessionDidClose(keepPartial: true)
            sender = nil
        }
    }

    public func sessionDidClose(_ reason: ControlCloseReason) {
        let keep: Bool
        switch reason {
        case .revoked:
            receiver?.forgetDevice()
            return
        case .userDisconnect, .peerEnded, .connectionLost, .channelFailed, .cryptoFailure:
            keep = true
        }
        receiver?.sessionDidClose(keepPartial: keep)
        sender = nil
    }

    /// Offer local files to the peer (Mac → device or device → Mac).
    public func offerFiles(
        _ files: [FileTransferSender.LocalFile],
        context: ControlHandlerContext
    ) {
        guard negotiated?.canSend == true else { return }
        let sender = FileTransferSender(
            files: files,
            hasherFactory: hasherFactory,
            peerMaxFileSize: peerParams.maxFileSize
        )
        self.sender = sender
        let streamId = context.requestStream()
        if let outbound = sender.startNext(streamId: streamId, now: context.now) {
            applySender(outbound, context: context)
        }
    }

    public func pump(context: ControlHandlerContext) {
        if let receiver {
            apply(receiver.tick(now: context.now), context: context)
        }
        if let sender {
            syncSenderCredit(sender, context: context)
            let unhealthy = videoHealth.isUnhealthy(now: context.now)
            applySender(
                sender.tick(now: context.now, videoUnhealthy: unhealthy),
                context: context
            )
        }
    }

    /// Recent transfer rows for the Mac File Drop panel.
    public func transferSnapshots() -> [TransferSnapshot] {
        var rows: [TransferSnapshot] = []
        if let active = receiver?.active {
            rows.append(
                TransferSnapshot(
                    transferId: active.offer.transferId,
                    streamId: active.streamId,
                    sanitizedName: active.sanitizedName,
                    fileSize: active.offer.fileSize,
                    bytesTransferred: active.received,
                    state: active.state,
                    direction: .inbound,
                    batchIndex: active.offer.batchIndex,
                    batchCount: active.offer.batchCount
                )
            )
        }
        if let sender,
           let transferId = sender.transferId,
           let streamId = sender.streamId,
           sender.batchIndex < sender.batchFiles.count {
            let file = sender.batchFiles[sender.batchIndex]
            rows.append(
                TransferSnapshot(
                    transferId: transferId,
                    streamId: streamId,
                    sanitizedName: FileNameSanitizer.sanitize(file.name),
                    fileSize: file.source.source.size,
                    bytesTransferred: sender.bytesSent,
                    state: sender.state,
                    direction: .outbound,
                    batchIndex: UInt16(sender.batchIndex),
                    batchCount: UInt16(sender.batchFiles.count)
                )
            )
        }
        return rows
    }

    /// Cancel the active outbound and/or inbound transfer for this peer.
    public func cancelActive(context: ControlHandlerContext) {
        if let sender {
            applySender(sender.cancel(), context: context)
            self.sender = nil
        }
        if let receiver {
            apply(receiver.cancel(now: context.now), context: context)
        }
    }

    private func syncSenderCredit(
        _ sender: FileTransferSender,
        context: ControlHandlerContext
    ) {
        guard let streamId = sender.streamId,
              let dispatcher = context as? ControlDispatcher
        else { return }
        let available = dispatcher.sendCreditAvailable(streamId: streamId)
        if available > sender.creditAvailable {
            sender.onCredit(bytes: available &- sender.creditAvailable)
        }
    }

    private func apply(
        _ outbound: [FileTransferReceiver.Outbound],
        context: ControlHandlerContext
    ) {
        for item in outbound {
            switch item {
            case .accept(let accept, let streamId):
                guard let body = accept.encode() else { continue }
                _ = context.send(
                    ControlMessage(
                        capabilityId: ControlCapabilityId.fileTransfer,
                        messageType: FileTransferMessageType.accept,
                        streamId: streamId,
                        body: body
                    )
                )
            case .decline(let decline, let streamId):
                _ = context.send(
                    ControlMessage(
                        flags: [.endStream],
                        capabilityId: ControlCapabilityId.fileTransfer,
                        messageType: FileTransferMessageType.decline,
                        streamId: streamId,
                        body: decline.encode()
                    )
                )
            case .result(let result, let streamId):
                _ = context.send(
                    ControlMessage(
                        flags: [.endStream],
                        capabilityId: ControlCapabilityId.fileTransfer,
                        messageType: FileTransferMessageType.result,
                        streamId: streamId,
                        body: result.encode()
                    )
                )
            case .grantCredit(let streamId, let bytes):
                context.grantCredit(streamId: streamId, bytes: bytes)
            case .reset(let streamId, let code):
                context.resetStream(streamId, code: code)
            }
        }
    }

    private func applySender(
        _ outbound: [FileTransferSender.Outbound],
        context: ControlHandlerContext
    ) {
        for item in outbound {
            switch item {
            case .offer(let offer, let streamId):
                _ = context.send(FileTransferCodec.offerMessage(
                    streamId: streamId,
                    offer: offer
                ))
            case .start(let start, let streamId):
                _ = context.send(
                    ControlMessage(
                        capabilityId: ControlCapabilityId.fileTransfer,
                        messageType: FileTransferMessageType.start,
                        streamId: streamId,
                        body: start.encode()
                    )
                )
            case .data(let chunk, let streamId):
                if let message = FileTransferCodec.dataMessage(
                    streamId: streamId,
                    chunk: chunk
                ) {
                    _ = context.send(message)
                }
            case .finish(let finish, let streamId):
                guard let body = finish.encode() else { continue }
                _ = context.send(
                    ControlMessage(
                        flags: [.endStream],
                        capabilityId: ControlCapabilityId.fileTransfer,
                        messageType: FileTransferMessageType.finish,
                        streamId: streamId,
                        body: body
                    )
                )
            case .reset(let streamId, let code):
                context.resetStream(streamId, code: code)
            }
        }
    }
}
// swiftlint:enable type_body_length

public struct AlwaysHealthyVideo: VideoHealthSource {
    public init() {}
    public func isUnhealthy(now: Int) -> Bool {
        _ = now
        return false
    }
}
