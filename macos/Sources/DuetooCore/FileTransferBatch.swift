import Foundation

/// Batch-scoped consent tracking (Spec 021 section 3.4).
public struct FileBatchTracker: Equatable, Sendable {
    public struct OpenBatch: Equatable, Sendable {
        public var batchId: Data
        public var deviceId: Data
        public var batchCount: UInt16
        public var batchTotalSize: UInt64
        public var nextIndex: UInt16
        public var runningSize: UInt64
        public var lastMessageMs: Int
        public var accepted: Bool
        public var closed: Bool
    }

    public private(set) var batches: [Data: OpenBatch] = [:]

    public init() {}

    public mutating func forgetExpired(now: Int) {
        batches = batches.filter {
            !$0.value.closed
                && now - $0.value.lastMessageMs < FileTransferLimits.batchForgetMs
        }
    }

    public mutating func clearSession() {
        batches.removeAll()
    }

    /// Validates an incoming offer against batch rules. Returns a decline code or nil.
    public mutating func validateOffer(
        deviceId: Data,
        offer: FileOffer,
        now: Int
    ) -> UInt16? {
        forgetExpired(now: now)
        let key = Self.key(deviceId: deviceId, batchId: offer.batchId)
        if var batch = batches[key] {
            guard !batch.closed, batch.accepted else {
                return FileTransferErrorCode.batchViolation
            }
            guard offer.batchIndex == batch.nextIndex,
                  offer.batchIndex < batch.batchCount,
                  offer.batchCount == batch.batchCount,
                  offer.batchTotalSize == batch.batchTotalSize
            else {
                batch.closed = true
                batches[key] = batch
                return FileTransferErrorCode.batchViolation
            }
            let nextSize = batch.runningSize &+ offer.fileSize
            guard nextSize <= batch.batchTotalSize else {
                batch.closed = true
                batches[key] = batch
                return FileTransferErrorCode.batchViolation
            }
            batch.nextIndex &+= 1
            batch.runningSize = nextSize
            batch.lastMessageMs = now
            if batch.nextIndex >= batch.batchCount { batch.closed = true }
            batches[key] = batch
            return nil
        }
        guard offer.batchIndex == 0 else {
            return FileTransferErrorCode.batchViolation
        }
        batches[key] = OpenBatch(
            batchId: offer.batchId,
            deviceId: deviceId,
            batchCount: offer.batchCount,
            batchTotalSize: offer.batchTotalSize,
            nextIndex: 1,
            runningSize: offer.fileSize,
            lastMessageMs: now,
            accepted: false,
            closed: false
        )
        return nil
    }

    public mutating func markAccepted(deviceId: Data, batchId: Data, now: Int) {
        let key = Self.key(deviceId: deviceId, batchId: batchId)
        batches[key]?.accepted = true
        batches[key]?.lastMessageMs = now
    }

    public mutating func close(deviceId: Data, batchId: Data) {
        let key = Self.key(deviceId: deviceId, batchId: batchId)
        batches[key]?.closed = true
    }

    public func isAccepted(deviceId: Data, batchId: Data) -> Bool {
        let key = Self.key(deviceId: deviceId, batchId: batchId)
        return batches[key]?.accepted == true && batches[key]?.closed != true
            || batches[key]?.accepted == true
    }

    public func needsPrompt(deviceId: Data, batchId: Data) -> Bool {
        let key = Self.key(deviceId: deviceId, batchId: batchId)
        guard let batch = batches[key] else { return true }
        return !batch.accepted
    }

    private static func key(deviceId: Data, batchId: Data) -> Data {
        deviceId + batchId
    }
}
