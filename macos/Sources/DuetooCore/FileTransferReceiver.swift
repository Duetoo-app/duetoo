import Foundation

/// Pure receiver pipeline for one peer (Spec 021 section 4.2).
public final class FileTransferReceiver {
    public struct Active: Equatable {
        public var offer: FileOffer
        public var streamId: UInt32
        public var sanitizedName: String
        public var state: TransferState
        public var expectedOffset: UInt64
        public var received: UInt64
        public var publishedName: String?
        public var creditPending: UInt32
    }

    public private(set) var active: Active?
    public private(set) var pendingOffers: [Active] = []
    public private(set) var recentDeclines: [Int] = []
    public private(set) var rateLimited = false
    public private(set) var batch = FileBatchTracker()
    public private(set) var lastResultCode: UInt16?
    public var snapshots: [TransferSnapshot] = []

    private let deviceId: Data
    private let peerParams: FileTransferParams
    private let resumeNegotiated: Bool
    private let sink: FileSink
    private let hasherFactory: IncrementalHasherFactory
    private let freeSpace: FreeSpaceProbe
    private let prompter: ConsentPrompter
    private let journal: JournalStore
    private let deviceLabel: String
    private var hasher: IncrementalHasher?
    private var lastDurableJournalMs = 0
    private var lastDurableJournalBytes: UInt64 = 0
    private var promptDeadlineMs: Int?

    public init(
        deviceId: Data,
        peerParams: FileTransferParams,
        resumeNegotiated: Bool,
        sink: FileSink,
        hasherFactory: IncrementalHasherFactory,
        freeSpace: FreeSpaceProbe,
        prompter: ConsentPrompter,
        journal: JournalStore,
        deviceLabel: String = "Device"
    ) {
        self.deviceId = deviceId
        self.peerParams = peerParams
        self.resumeNegotiated = resumeNegotiated
        self.sink = sink
        self.hasherFactory = hasherFactory
        self.freeSpace = freeSpace
        self.prompter = prompter
        self.journal = journal
        self.deviceLabel = deviceLabel
    }

    public enum Outbound: Equatable {
        case accept(FileAccept, streamId: UInt32)
        case decline(FileDecline, streamId: UInt32)
        case result(FileResult, streamId: UInt32)
        case grantCredit(streamId: UInt32, bytes: UInt32)
        case reset(streamId: UInt32, code: UInt16)
    }

    /// Handle an inbound capability message. Returns messages to send.
    public func handle(
        _ message: ControlMessage,
        now: Int
    ) -> [Outbound] {
        switch message.messageType {
        case FileTransferMessageType.offer:
            return handleOffer(message, now: now)
        case FileTransferMessageType.start:
            return handleStart(message, now: now)
        case FileTransferMessageType.data:
            return handleData(message, now: now)
        case FileTransferMessageType.finish:
            return handleFinish(message, now: now)
        default:
            return []
        }
    }

    public func tick(now: Int) -> [Outbound] {
        guard let deadline = promptDeadlineMs,
              let current = active ?? pendingOffers.first,
              current.state == .awaitingConsent,
              now >= deadline
        else { return [] }
        promptDeadlineMs = nil
        return decline(
            streamId: current.streamId,
            code: FileTransferErrorCode.declinedByUser,
            now: now,
            recordDecline: true
        )
    }

    public func cancel(now: Int) -> [Outbound] {
        guard let current = active else { return [] }
        sink.abort()
        journal.remove(transferId: current.offer.transferId)
        batch.close(deviceId: deviceId, batchId: current.offer.batchId)
        active = nil
        return [.reset(streamId: current.streamId, code: ControlErrorCode.cancelledByUser)]
    }

    public func sessionDidClose(keepPartial: Bool) {
        prompter.cancelPrompt()
        if let current = active {
            if keepPartial {
                // journal already holds durable offset
            } else {
                sink.abort()
                journal.remove(transferId: current.offer.transferId)
            }
        }
        active = nil
        pendingOffers.removeAll()
        batch.clearSession()
    }

    public func forgetDevice() {
        sink.abort()
        if let current = active {
            journal.remove(transferId: current.offer.transferId)
        }
        journal.removeAll(forDeviceId: deviceId)
        active = nil
        pendingOffers.removeAll()
        batch.clearSession()
    }

    // MARK: - Offer

    private func handleOffer(_ message: ControlMessage, now: Int) -> [Outbound] {
        guard let offer = FileOffer.decode(message.body) else {
            return [.reset(streamId: message.streamId, code: ControlErrorCode.badMessage)]
        }
        pruneDeclines(now: now)
        if rateLimited {
            return decline(
                streamId: message.streamId,
                code: FileTransferErrorCode.rateLimited,
                now: now,
                recordDecline: false
            )
        }
        if offer.fileSize > peerParams.maxFileSize {
            return decline(
                streamId: message.streamId,
                code: FileTransferErrorCode.fileTooLarge,
                now: now,
                recordDecline: false
            )
        }
        let needed = FileTransferLimits.freeSpaceNeeded(fileSize: offer.fileSize)
        if freeSpace.availableBytes() < needed {
            return decline(
                streamId: message.streamId,
                code: FileTransferErrorCode.noSpace,
                now: now,
                recordDecline: false
            )
        }
        let activeCount = (active != nil ? 1 : 0)
        if activeCount >= Int(peerParams.maxConcurrentIncoming)
            || pendingOffers.count >= FileTransferLimits.maxPendingOffers
        {
            return decline(
                streamId: message.streamId,
                code: FileTransferErrorCode.busy,
                now: now,
                recordDecline: false
            )
        }
        if let code = batch.validateOffer(deviceId: deviceId, offer: offer, now: now) {
            return decline(
                streamId: message.streamId,
                code: code,
                now: now,
                recordDecline: false
            )
        }
        let sanitized = FileNameSanitizer.sanitize(offer.name)
        let entry = Active(
            offer: offer,
            streamId: message.streamId,
            sanitizedName: sanitized,
            state: .awaitingConsent,
            expectedOffset: 0,
            received: 0,
            publishedName: nil,
            creditPending: 0
        )

        if resumeNegotiated,
           offer.resumeOfEarlierAttempt,
           let journalEntry = matchingJournal(offer),
           !journalEntry.isExpired(now: now)
        {
            return autoAcceptResume(entry, journal: journalEntry, now: now)
        }

        if batch.isAccepted(deviceId: deviceId, batchId: offer.batchId),
           !batch.needsPrompt(deviceId: deviceId, batchId: offer.batchId)
            || (batch.batches[
                deviceId + offer.batchId
            ]?.accepted == true && offer.batchIndex > 0)
        {
            return acceptNow(entry, resumeOffset: 0, prefixHash: nil, now: now)
        }

        if offer.batchIndex == 0 {
            pendingOffers.append(entry)
            if active == nil { active = entry }
            promptDeadlineMs = now + FileTransferLimits.promptTimeoutMs
            let risky = FileNameSanitizer.isRiskyExecutable(sanitized)
            prompter.prompt(
                deviceLabel: deviceLabel,
                sanitizedNames: [sanitized],
                fileCount: Int(offer.batchCount),
                totalSize: offer.batchTotalSize,
                risky: risky,
                now: now
            ) { [weak self] decision in
                _ = self?.resolvePrompt(decision, streamId: message.streamId, now: now)
            }
            return []
        }

        // Later file of an accepted batch
        if batch.batches[deviceId + offer.batchId]?.accepted == true {
            return acceptNow(entry, resumeOffset: 0, prefixHash: nil, now: now)
        }
        return decline(
            streamId: message.streamId,
            code: FileTransferErrorCode.batchViolation,
            now: now,
            recordDecline: false
        )
    }

    public func resolvePrompt(
        _ decision: ConsentDecision,
        streamId: UInt32,
        now: Int
    ) -> [Outbound] {
        promptDeadlineMs = nil
        switch decision {
        case .accept:
            guard var entry = active ?? pendingOffers.first(where: {
                $0.streamId == streamId
            }) else { return [] }
            batch.markAccepted(
                deviceId: deviceId,
                batchId: entry.offer.batchId,
                now: now
            )
            return acceptNow(entry, resumeOffset: 0, prefixHash: nil, now: now)
        case .decline, .timeout:
            return decline(
                streamId: streamId,
                code: FileTransferErrorCode.declinedByUser,
                now: now,
                recordDecline: true
            )
        }
    }

    private func autoAcceptResume(
        _ entry: Active,
        journal journalEntry: FileTransferJournalEntry,
        now: Int
    ) -> [Outbound] {
        do {
            try sink.reopen(bytesDurable: journalEntry.bytesDurable)
            let prefix = try sink.readPrefix(length: journalEntry.bytesDurable)
            let hasher = hasherFactory.make()
            hasher.update(prefix)
            self.hasher = hasher
            let hash = hasherFactory.make()
            hash.update(prefix)
            let prefixHash = hash.finalize()
            // Seed running hasher from prefix bytes already hashed above.
            self.hasher = hasherFactory.make()
            self.hasher?.update(prefix)
            return acceptNow(
                entry,
                resumeOffset: journalEntry.bytesDurable,
                prefixHash: prefixHash,
                now: now
            )
        } catch {
            return decline(
                streamId: entry.streamId,
                code: FileTransferErrorCode.resumeRejected,
                now: now,
                recordDecline: false
            )
        }
    }

    private func matchingJournal(_ offer: FileOffer) -> FileTransferJournalEntry? {
        journal.loadAll().first {
            $0.deviceId == deviceId
                && $0.transferId == offer.transferId
                && $0.fileSize == offer.fileSize
                && $0.batchId == offer.batchId
        }
    }

    private func acceptNow(
        _ entry: Active,
        resumeOffset: UInt64,
        prefixHash: Data?,
        now: Int
    ) -> [Outbound] {
        var updated = entry
        do {
            if resumeOffset == 0 {
                try sink.create(
                    nameHint: entry.sanitizedName,
                    transferId: entry.offer.transferId
                )
                hasher = hasherFactory.make()
            } else {
                try sink.truncate(to: resumeOffset)
            }
        } catch {
            return decline(
                streamId: entry.streamId,
                code: FileTransferErrorCode.ioError,
                now: now,
                recordDecline: false
            )
        }
        updated.state = .accepted
        updated.expectedOffset = resumeOffset
        updated.received = resumeOffset
        active = updated
        pendingOffers.removeAll { $0.streamId == entry.streamId }
        upsertJournal(updated, now: now)
        let accept = FileAccept(
            transferId: entry.offer.transferId,
            resumeOffset: resumeOffset,
            prefixHash: prefixHash
        )
        return [
            .accept(accept, streamId: entry.streamId),
            .grantCredit(
                streamId: entry.streamId,
                bytes: FileTransferLimits.streamWindowTopUp
            ),
            .grantCredit(
                streamId: 0,
                bytes: FileTransferLimits.connectionWindowTopUp
            )
        ]
    }

    // MARK: - Data path

    private func handleStart(_ message: ControlMessage, now: Int) -> [Outbound] {
        guard var current = active, current.streamId == message.streamId,
              let start = FileStart.decode(message.body)
        else {
            return [.reset(streamId: message.streamId, code: ControlErrorCode.badMessage)]
        }
        if start.offset == 0 && current.received > 0 {
            do {
                try sink.truncate(to: 0)
                hasher = hasherFactory.make()
                current.received = 0
            } catch {
                return fail(current, code: FileTransferErrorCode.ioError, now: now)
            }
        }
        current.expectedOffset = start.offset
        current.received = start.offset
        current.state = .transferring
        active = current
        return []
    }

    private func handleData(_ message: ControlMessage, now: Int) -> [Outbound] {
        guard var current = active, current.streamId == message.streamId,
              current.state == .transferring || current.state == .accepted
        else {
            return [.reset(streamId: message.streamId, code: ControlErrorCode.badMessage)]
        }
        let chunk = message.body
        guard !chunk.isEmpty, chunk.count <= FileTransferLimits.chunkSize else {
            return fail(current, code: FileTransferErrorCode.sizeMismatch, now: now)
        }
        let newReceived = current.received &+ UInt64(chunk.count)
        if newReceived > current.offer.fileSize {
            return fail(current, code: FileTransferErrorCode.sizeMismatch, now: now)
        }
        do {
            try sink.write(offset: current.received, bytes: chunk)
        } catch {
            return fail(current, code: FileTransferErrorCode.ioError, now: now)
        }
        hasher?.update(chunk)
        current.received = newReceived
        current.expectedOffset = newReceived
        current.state = .transferring
        active = current
        maybeJournal(current, now: now)
        return [
            .grantCredit(streamId: message.streamId, bytes: UInt32(chunk.count))
        ]
    }

    private func handleFinish(_ message: ControlMessage, now: Int) -> [Outbound] {
        guard var current = active, current.streamId == message.streamId,
              let finish = FileFinish.decode(message.body)
        else {
            return [.reset(streamId: message.streamId, code: ControlErrorCode.badMessage)]
        }
        current.state = .verifying
        active = current
        guard current.received == current.offer.fileSize,
              finish.totalSize == current.offer.fileSize,
              finish.totalSize == current.received
        else {
            return fail(current, code: FileTransferErrorCode.sizeMismatch, now: now)
        }
        let digest = hasher?.finalize() ?? Data()
        guard digest == finish.sha256 else {
            return fail(current, code: FileTransferErrorCode.hashMismatch, now: now)
        }
        do {
            let published = try sink.publish(finalName: current.sanitizedName)
            current.publishedName = published
            current.state = .completed
            active = current
            journal.remove(transferId: current.offer.transferId)
            lastResultCode = FileTransferErrorCode.ok
            let streamId = current.streamId
            active = nil
            return [.result(FileResult(code: 0), streamId: streamId)]
        } catch {
            return fail(current, code: FileTransferErrorCode.ioError, now: now)
        }
    }

    // MARK: - Helpers

    private func decline(
        streamId: UInt32,
        code: UInt16,
        now: Int,
        recordDecline: Bool
    ) -> [Outbound] {
        if let current = active, current.streamId == streamId {
            batch.close(deviceId: deviceId, batchId: current.offer.batchId)
            active = nil
        }
        pendingOffers.removeAll { $0.streamId == streamId }
        if recordDecline {
            recentDeclines.append(now)
            pruneDeclines(now: now)
            if recentDeclines.count >= FileTransferLimits.declinesBeforeBlock {
                rateLimited = true
            }
        }
        lastResultCode = code
        return [.decline(FileDecline(code: code), streamId: streamId)]
    }

    private func fail(_ current: Active, code: UInt16, now: Int) -> [Outbound] {
        _ = now
        let deletePartial = [
            FileTransferErrorCode.hashMismatch,
            FileTransferErrorCode.sizeMismatch,
            FileTransferErrorCode.batchViolation,
            ControlErrorCode.cancelledByUser,
            ControlErrorCode.permissionRevoked
        ].contains(code)
        if deletePartial {
            sink.abort()
            journal.remove(transferId: current.offer.transferId)
        }
        lastResultCode = code
        active = nil
        return [.result(FileResult(code: code), streamId: current.streamId)]
    }

    private func pruneDeclines(now: Int) {
        recentDeclines = recentDeclines.filter {
            now - $0 < FileTransferLimits.declineWindowMs
        }
    }

    private func upsertJournal(_ current: Active, now: Int) {
        journal.upsert(
            FileTransferJournalEntry(
                deviceId: deviceId,
                transferId: current.offer.transferId,
                batchId: current.offer.batchId,
                batchIndex: current.offer.batchIndex,
                batchCount: current.offer.batchCount,
                batchTotalSize: current.offer.batchTotalSize,
                sanitizedName: current.sanitizedName,
                fileSize: current.offer.fileSize,
                bytesDurable: sink.durableOffset,
                createdAtMs: now
            )
        )
        lastDurableJournalMs = now
        lastDurableJournalBytes = sink.durableOffset
    }

    private func maybeJournal(_ current: Active, now: Int) {
        let durable = sink.durableOffset
        let bytesDelta = durable &- lastDurableJournalBytes
        let timeDelta = now - lastDurableJournalMs
        guard bytesDelta >= FileTransferLimits.durableJournalIntervalBytes
            || timeDelta >= FileTransferLimits.durableJournalIntervalMs
        else { return }
        upsertJournal(current, now: now)
    }
}
