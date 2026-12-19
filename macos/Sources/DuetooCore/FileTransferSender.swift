import Foundation

/// Pure sender pipeline for one batch of files (Spec 021 section 4.3).
public final class FileTransferSender {
    public struct QueuedFile: Equatable {
        public var source: FileSourceBox
        public var name: String
        public var mime: String
        public var transferId: Data
    }

    /// Type-erased FileSource for Equatable snapshots in tests.
    public struct FileSourceBox: Equatable {
        public let id: ObjectIdentifier
        public let source: FileSource

        public init(_ source: FileSource) {
            self.source = source
            self.id = ObjectIdentifier(source as AnyObject)
        }

        public static func == (lhs: FileSourceBox, rhs: FileSourceBox) -> Bool {
            lhs.id == rhs.id
        }
    }

    public private(set) var state: TransferState = .offered
    public private(set) var streamId: UInt32?
    public private(set) var transferId: Data?
    public private(set) var bytesSent: UInt64 = 0
    public private(set) var creditAvailable: UInt32 = 0
    public private(set) var readAhead: [Data] = []
    public private(set) var batchId: Data
    public private(set) var batchFiles: [QueuedFile]
    public private(set) var batchIndex: Int = 0
    public var pacer = TransferPacer()

    private let hasherFactory: IncrementalHasherFactory
    private let peerMaxFileSize: UInt64
    private var hasher: IncrementalHasher?
    private var startOffset: UInt64 = 0
    private var offerDeadlineMs: Int?
    private var currentSource: FileSource?
    private var currentName = ""
    private var currentMime = ""
    private var currentSize: UInt64 = 0
    private var currentModified: Int64 = 0

    public struct LocalFile {
        public var source: FileSource
        public var name: String
        public var mime: String

        public init(source: FileSource, name: String, mime: String) {
            self.source = source
            self.name = name
            self.mime = mime
        }
    }

    public init(
        files: [LocalFile],
        batchId: Data = Data((0..<8).map { _ in UInt8.random(in: 0...255) }),
        hasherFactory: IncrementalHasherFactory,
        peerMaxFileSize: UInt64 = FileTransferLimits.maxFileSize
    ) {
        self.batchId = batchId
        self.hasherFactory = hasherFactory
        self.peerMaxFileSize = peerMaxFileSize
        self.batchFiles = files.map { file in
            QueuedFile(
                source: FileSourceBox(file.source),
                name: file.name,
                mime: file.mime,
                transferId: Data((0..<16).map { _ in UInt8.random(in: 0...255) })
            )
        }
    }

    public enum Outbound: Equatable {
        case offer(FileOffer, streamId: UInt32)
        case start(FileStart, streamId: UInt32)
        case data(Data, streamId: UInt32)
        case finish(FileFinish, streamId: UInt32)
        case reset(streamId: UInt32, code: UInt16)
    }

    /// Open the next file's stream (caller allocates streamId via context).
    public func startNext(
        streamId: UInt32,
        now: Int
    ) -> [Outbound]? {
        guard batchIndex < batchFiles.count else { return nil }
        let file = batchFiles[batchIndex]
        let source = file.source.source
        if source.size > peerMaxFileSize {
            batchIndex += 1
            return startNext(streamId: streamId, now: now)
        }
        currentSource = source
        currentName = FileNameSanitizer.sanitize(file.name)
        currentMime = String(file.mime.prefix(FileTransferLimits.maxMimeBytes))
        currentSize = source.size
        currentModified = source.modifiedMillis
        transferId = file.transferId
        self.streamId = streamId
        bytesSent = 0
        creditAvailable = 0
        readAhead = []
        hasher = hasherFactory.make()
        startOffset = 0
        state = .awaitingConsent
        offerDeadlineMs = now + FileTransferLimits.promptTimeoutMs
        let total = batchFiles.reduce(UInt64(0)) { $0 + $1.source.source.size }
        let offer = FileOffer(
            transferId: file.transferId,
            batchId: batchId,
            batchIndex: UInt16(batchIndex),
            batchCount: UInt16(batchFiles.count),
            batchTotalSize: total,
            fileSize: source.size,
            modifiedMillis: source.modifiedMillis,
            hashAlgo: 1,
            flags: 0,
            name: currentName,
            mime: currentMime
        )
        return [.offer(offer, streamId: streamId)]
    }

    public func handle(_ message: ControlMessage, now: Int) -> [Outbound] {
        guard let streamId, message.streamId == streamId else { return [] }
        switch message.messageType {
        case FileTransferMessageType.accept:
            return handleAccept(message, now: now)
        case FileTransferMessageType.decline:
            state = .declined
            self.streamId = nil
            batchIndex = batchFiles.count
            return []
        case FileTransferMessageType.result:
            return handleResult(message)
        default:
            return []
        }
    }

    public func onCredit(bytes: UInt32) {
        creditAvailable = creditAvailable &+ bytes
    }

    public func tick(now: Int, videoUnhealthy: Bool) -> [Outbound] {
        if state == .awaitingConsent,
           let deadline = offerDeadlineMs,
           now >= deadline,
           let streamId {
            state = .cancelled
            self.streamId = nil
            return [.reset(streamId: streamId, code: ControlErrorCode.cancelledByUser)]
        }
        guard state == .transferring || state == .accepted,
              let streamId,
              let source = currentSource
        else { return [] }
        guard pacer.allowSend(now: now, videoUnhealthy: videoUnhealthy) else {
            return []
        }
        fillReadAhead(source: source)
        var outbound: [Outbound] = []
        while let chunk = readAhead.first,
              creditAvailable >= UInt32(chunk.count) {
            readAhead.removeFirst()
            creditAvailable -= UInt32(chunk.count)
            hasher?.update(chunk)
            bytesSent &+= UInt64(chunk.count)
            outbound.append(.data(chunk, streamId: streamId))
        }
        if bytesSent >= currentSize, readAhead.isEmpty, outbound.isEmpty || bytesSent == currentSize {
            return outbound + finishIfReady(streamId: streamId, source: source)
        }
        if bytesSent == currentSize, readAhead.isEmpty {
            return outbound + finishIfReady(streamId: streamId, source: source)
        }
        return outbound
    }

    public func cancel() -> [Outbound] {
        guard let streamId else { return [] }
        state = .cancelled
        self.streamId = nil
        return [.reset(streamId: streamId, code: ControlErrorCode.cancelledByUser)]
    }

    private func handleAccept(_ message: ControlMessage, now: Int) -> [Outbound] {
        guard let accept = FileAccept.decode(message.body),
              accept.transferId == transferId,
              let streamId,
              let source = currentSource
        else { return [] }
        offerDeadlineMs = nil
        var offset = accept.resumeOffset
        if offset > 0, let prefixHash = accept.prefixHash {
            do {
                let prefix = try source.read(offset: 0, length: Int(offset))
                let probe = hasherFactory.make()
                probe.update(prefix)
                if probe.finalize() != prefixHash {
                    offset = 0
                } else {
                    hasher = hasherFactory.make()
                    hasher?.update(prefix)
                }
            } catch {
                offset = 0
            }
        }
        if offset == 0 { hasher = hasherFactory.make() }
        startOffset = offset
        bytesSent = offset
        state = .transferring
        fillReadAhead(source: source)
        return [.start(FileStart(offset: offset), streamId: streamId)]
    }

    private func handleResult(_ message: ControlMessage) -> [Outbound] {
        guard let result = FileResult.decode(message.body) else { return [] }
        if result.code == 0 {
            state = .completed
            batchIndex += 1
        } else {
            state = .failed(result.code)
            batchIndex = batchFiles.count
        }
        streamId = nil
        return []
    }

    private func fillReadAhead(source: FileSource) {
        let maxBuffered = FileTransferLimits.readAheadChunks
        while readAhead.count < maxBuffered {
            let offset = startOffset + bytesSent
                + readAhead.reduce(UInt64(0)) { $0 + UInt64($1.count) }
            // bytesSent already includes in-flight conceptually; use offset from start
            let already = bytesSent + readAhead.reduce(UInt64(0)) { $0 + UInt64($1.count) }
            guard already < currentSize else { return }
            let remaining = Int(min(
                UInt64(FileTransferLimits.chunkSize),
                currentSize - already
            ))
            guard remaining > 0 else { return }
            do {
                let data = try source.read(offset: already, length: remaining)
                guard !data.isEmpty else { return }
                readAhead.append(data)
            } catch {
                return
            }
        }
    }

    private func finishIfReady(streamId: UInt32, source: FileSource) -> [Outbound] {
        guard source.stillMatches(size: currentSize, modifiedMillis: currentModified)
        else {
            state = .failed(FileTransferErrorCode.sourceUnavailable)
            self.streamId = nil
            return [
                .reset(
                    streamId: streamId,
                    code: FileTransferErrorCode.sourceUnavailable
                )
            ]
        }
        guard let digest = hasher?.finalize() else { return [] }
        state = .verifying
        let finish = FileFinish(totalSize: currentSize, sha256: digest)
        guard let encoded = finish.encode() else { return [] }
        _ = encoded
        self.streamId = streamId
        return [.finish(finish, streamId: streamId)]
    }
}
