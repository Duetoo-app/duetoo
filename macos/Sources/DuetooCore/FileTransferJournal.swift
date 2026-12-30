import Foundation

/// Durable resume journal entry (Spec 021 section 4.5).
public struct FileTransferJournalEntry: Equatable, Sendable {
    public var deviceId: Data
    public var transferId: Data
    public var batchId: Data
    public var batchIndex: UInt16
    public var batchCount: UInt16
    public var batchTotalSize: UInt64
    public var sanitizedName: String
    public var fileSize: UInt64
    public var bytesDurable: UInt64
    public var createdAtMs: Int

    public init(
        deviceId: Data,
        transferId: Data,
        batchId: Data,
        batchIndex: UInt16,
        batchCount: UInt16,
        batchTotalSize: UInt64,
        sanitizedName: String,
        fileSize: UInt64,
        bytesDurable: UInt64,
        createdAtMs: Int
    ) {
        self.deviceId = deviceId
        self.transferId = transferId
        self.batchId = batchId
        self.batchIndex = batchIndex
        self.batchCount = batchCount
        self.batchTotalSize = batchTotalSize
        self.sanitizedName = sanitizedName
        self.fileSize = fileSize
        self.bytesDurable = bytesDurable
        self.createdAtMs = createdAtMs
    }

    public func isExpired(now: Int) -> Bool {
        now - createdAtMs >= FileTransferLimits.journalTtlMs
    }
}

public final class InMemoryJournalStore: JournalStore {
    private var entries: [Data: FileTransferJournalEntry] = [:]

    public init() {}

    public func loadAll() -> [FileTransferJournalEntry] {
        Array(entries.values)
    }

    public func upsert(_ entry: FileTransferJournalEntry) {
        entries[entry.transferId] = entry
    }

    public func remove(transferId: Data) {
        entries[transferId] = nil
    }

    public func removeAll(forDeviceId deviceId: Data) {
        entries = entries.filter { $0.value.deviceId != deviceId }
    }

    public func entry(transferId: Data) -> FileTransferJournalEntry? {
        entries[transferId]
    }
}
