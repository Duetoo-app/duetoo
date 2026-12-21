import Foundation

/// Incremental SHA-256 over streaming file bytes.
public protocol IncrementalHasher: AnyObject {
    func update(_ data: Data)
    func finalize() -> Data
}

public protocol IncrementalHasherFactory {
    func make() -> IncrementalHasher
}

/// Readable file source for the sender.
public protocol FileSource: AnyObject {
    var size: UInt64 { get }
    var modifiedMillis: Int64 { get }
    func read(offset: UInt64, length: Int) throws -> Data
    /// Re-stat; returns false when size or mtime changed / unreadable.
    func stillMatches(size: UInt64, modifiedMillis: Int64) -> Bool
}

/// Writable partial + publish seam for the receiver.
public protocol FileSink: AnyObject {
    var durableOffset: UInt64 { get }
    func create(nameHint: String, transferId: Data) throws
    func write(offset: UInt64, bytes: Data) throws
    func truncate(to offset: UInt64) throws
    func publish(finalName: String) throws -> String
    func abort()
    func reopen(bytesDurable: UInt64) throws
    /// Re-read prefix for resume prefixHash.
    func readPrefix(length: UInt64) throws -> Data
}

public protocol FreeSpaceProbe {
    func availableBytes() -> UInt64
}

public enum ConsentDecision: Equatable, Sendable {
    case accept
    case decline
    case timeout
}

public struct ConsentPromptRequest: Equatable, Sendable {
    public var deviceLabel: String
    public var sanitizedNames: [String]
    public var fileCount: Int
    public var totalSize: UInt64
    public var risky: Bool
    public var now: Int

    public init(
        deviceLabel: String,
        sanitizedNames: [String],
        fileCount: Int,
        totalSize: UInt64,
        risky: Bool,
        now: Int
    ) {
        self.deviceLabel = deviceLabel
        self.sanitizedNames = sanitizedNames
        self.fileCount = fileCount
        self.totalSize = totalSize
        self.risky = risky
        self.now = now
    }
}

public protocol ConsentPrompter: AnyObject {
    // swiftlint:disable:next function_parameter_count
    func prompt(
        deviceLabel: String,
        sanitizedNames: [String],
        fileCount: Int,
        totalSize: UInt64,
        risky: Bool,
        now: Int,
        respond: @escaping (ConsentDecision) -> Void
    )
    func cancelPrompt()
}

public protocol TransferClock {
    func nowMs() -> Int
}

public protocol VideoHealthSource {
    /// True when video looks unhealthy (ABR unhealthy recently or pending VIDF age).
    func isUnhealthy(now: Int) -> Bool
}

/// Tiny key-value store for per-device Files On/Off (own consent store).
public protocol FileTransferSettingsStore: AnyObject {
    func load(deviceId: Data) -> TrustEpochStamped<Bool>?
    func save(deviceId: Data, enabled: Bool, epoch: TrustEpoch)
    func remove(deviceId: Data)
}

/// Journal persistence for resume.
public protocol JournalStore: AnyObject {
    func loadAll() -> [FileTransferJournalEntry]
    func upsert(_ entry: FileTransferJournalEntry)
    func remove(transferId: Data)
    func removeAll(forDeviceId deviceId: Data)
}
