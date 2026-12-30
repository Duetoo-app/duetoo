import Foundation

/// What a send handed to the socket is, for in-flight accounting.
public enum SendKind: Sendable {
    case video
    case bulk
    case other
}

/// Read-only view of the send accounting; the only input to `ControlLinkHealth`.
public protocol LinkAccounting: AnyObject {
    var bytesInFlight: Int { get }
    var bulkBytesInFlight: Int { get }
    func oldestUnconfirmedVideoSendAge(now: Int) -> Int?
    func writerQueueAge(now: Int) -> Int?
}

/// Snapshot a feature pacer reads through `context.linkHealth`. Ages are milliseconds.
public struct ControlLinkHealth: Equatable, Sendable {
    public var oldestUnconfirmedVideoSendAge: Int?
    public var bytesInFlight: Int
    public var bulkBytesInFlight: Int
    public var writerQueueAge: Int?
    public var videoStallThreshold: Int

    public static let defaultVideoStallThreshold = 500

    public static var idle: ControlLinkHealth {
        ControlLinkHealth(
            oldestUnconfirmedVideoSendAge: nil,
            bytesInFlight: 0,
            bulkBytesInFlight: 0,
            writerQueueAge: nil,
            videoStallThreshold: defaultVideoStallThreshold
        )
    }

    public init(
        oldestUnconfirmedVideoSendAge: Int?,
        bytesInFlight: Int,
        bulkBytesInFlight: Int,
        writerQueueAge: Int?,
        videoStallThreshold: Int
    ) {
        self.oldestUnconfirmedVideoSendAge = oldestUnconfirmedVideoSendAge
        self.bytesInFlight = bytesInFlight
        self.bulkBytesInFlight = bulkBytesInFlight
        self.writerQueueAge = writerQueueAge
        self.videoStallThreshold = videoStallThreshold
    }

    public init(
        accounting: LinkAccounting,
        now: Int,
        videoStallThreshold: Int = ControlLinkHealth.defaultVideoStallThreshold
    ) {
        self.init(
            oldestUnconfirmedVideoSendAge: accounting.oldestUnconfirmedVideoSendAge(now: now),
            bytesInFlight: accounting.bytesInFlight,
            bulkBytesInFlight: accounting.bulkBytesInFlight,
            writerQueueAge: accounting.writerQueueAge(now: now),
            videoStallThreshold: videoStallThreshold
        )
    }
}

/// Tracks bytes handed to the socket and not yet confirmed (the same bookkeeping the
/// send-ack watchdog needs), plus the Android-style unwritten-record queue.
public final class SendAccountingLedger: LinkAccounting {
    private struct Entry {
        var bytes: Int
        var kind: SendKind
        var handedOffAt: Int
    }

    private var inFlight: [UInt64: Entry] = [:]
    private var queued: [UInt64: Int] = [:]
    private var nextToken: UInt64 = 1

    public init() {}

    public var bytesInFlight: Int { inFlight.values.reduce(0) { $0 + $1.bytes } }

    public var bulkBytesInFlight: Int {
        inFlight.values.filter { $0.kind == .bulk }.reduce(0) { $0 + $1.bytes }
    }

    public func oldestUnconfirmedVideoSendAge(now: Int) -> Int? {
        inFlight.values.filter { $0.kind == .video }.map(\.handedOffAt).min().map { now - $0 }
    }

    public func writerQueueAge(now: Int) -> Int? {
        queued.values.min().map { now - $0 }
    }

    public func didHandOff(bytes: Int, kind: SendKind, now: Int) -> UInt64 {
        let token = allocateToken()
        inFlight[token] = Entry(bytes: bytes, kind: kind, handedOffAt: now)
        return token
    }

    public func didConfirm(_ token: UInt64) {
        inFlight.removeValue(forKey: token)
    }

    public func didQueue(now: Int) -> UInt64 {
        let token = allocateToken()
        queued[token] = now
        return token
    }

    public func didWrite(_ token: UInt64) {
        queued.removeValue(forKey: token)
    }

    private func allocateToken() -> UInt64 {
        defer { nextToken += 1 }
        return nextToken
    }
}
