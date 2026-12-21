import Foundation

/// Tunable constants for Spec 021 file transfer (section 4.6).
public enum FileTransferLimits {
    public static let maxFileSize: UInt64 = 4 * 1024 * 1024 * 1024
    public static let maxBatchFiles = 100
    public static let maxBatchTotalSize: UInt64 = 16 * 1024 * 1024 * 1024
    public static let maxNameBytes = 255
    public static let maxMimeBytes = 127
    public static let maxConcurrentIncoming = 1
    public static let maxPendingOffers = 3
    public static let promptTimeoutMs = 60_000
    public static let declineWindowMs = 60_000
    public static let declinesBeforeBlock = 3
    public static let freeSpaceReserveMin: UInt64 = 64 * 1024 * 1024
    public static let freeSpaceReservePercent = 5
    public static let journalTtlMs = 86_400_000
    public static let chunkSize = 32_768
    /// Largest chunk a sender reads per DATA record. A full `chunkSize` chunk plus the
    /// control header, AEAD overhead and record prefix exceeds the scheduler's 32 KiB
    /// bulk record cap and would be refused at enqueue. Receivers still accept `chunkSize`.
    public static let senderChunkSize = 32_000
    public static let readAheadChunks = 2
    public static let streamWindowTopUp: UInt32 = 512 * 1024
    public static let connectionWindowTopUp: UInt32 = 1024 * 1024
    public static let maxInflightUnwritten = 1024 * 1024
    public static let batchForgetMs = 600_000
    public static let durableJournalIntervalBytes: UInt64 = 4 * 1024 * 1024
    public static let durableJournalIntervalMs = 2_000
    public static let creditStallMs = 30_000
    public static let maxUniqueSuffix = 999

    /// Bytes of free space the receiver needs before accepting `fileSize`.
    public static func freeSpaceNeeded(fileSize: UInt64) -> UInt64 {
        let fivePercent = fileSize / 20
        let reserve = max(fivePercent, freeSpaceReserveMin)
        return fileSize &+ reserve
    }
}
