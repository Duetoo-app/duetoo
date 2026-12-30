import Foundation

/// Sender-side priority classes (Spec 029 section 2.10): P0 legacy control first, P4 bulk last.
public enum SendClass: Int, CaseIterable, Sendable {
    case legacyControl
    case touch
    case realtime
    case interactive
    case bulk
}

/// Tunables for the scheduler. Every value is `[TUNE]` pending hardware tests H-029-05, 15 and 16.
public struct SendSchedulerConfig: Equatable, Sendable {
    public var highWaterBytes = 128 * 1024
    public var maxBulkRecordBytes = 32 * 1024
    public var interactiveGuardMs = 100
    public var bulkStarvationMs = 250
    public var bulkGuardRealtimeMaxWaitMs = 50

    public static let standard = SendSchedulerConfig()
}

/// One record waiting for the socket. `byteCount` is what it will occupy on the wire.
public struct ScheduledSend: Equatable, Sendable {
    public var id: Int
    public var sendClass: SendClass
    public var byteCount: Int
    public var enqueuedAt: Int
    public var expiresAt: Int?
    public var payload: Data

    public init(
        id: Int,
        sendClass: SendClass,
        byteCount: Int,
        enqueuedAt: Int,
        expiresAfter: Int? = nil,
        payload: Data = Data()
    ) {
        self.id = id
        self.sendClass = sendClass
        self.byteCount = byteCount
        self.enqueuedAt = enqueuedAt
        self.expiresAt = expiresAfter.map { enqueuedAt + $0 }
        self.payload = payload
    }
}

/// Decides which waiting record is handed to the socket next.
///
/// Sealing assigns the AEAD counter, so it must happen at dequeue and never at enqueue
/// (Spec 015 V7, V9). `drain` makes that the only way to turn an item into bytes.
public final class SendScheduler {
    private let config: SendSchedulerConfig
    private var queues: [SendClass: [ScheduledSend]] = [:]
    private var lastInteractiveGuard: Int?
    private var lastBulkGuard: Int?

    /// Items dropped because they expired before they were sealed.
    public private(set) var expiredCount = 0

    public init(config: SendSchedulerConfig = .standard) {
        self.config = config
    }

    public var waitingCount: Int { queues.values.reduce(0) { $0 + $1.count } }
    public var isEmpty: Bool { waitingCount == 0 }

    /// Returns false for a bulk record larger than the cap (a feature bug, never sent).
    @discardableResult
    public func enqueue(_ item: ScheduledSend) -> Bool {
        if item.sendClass == .bulk, item.byteCount > config.maxBulkRecordBytes { return false }
        queues[item.sendClass, default: []].append(item)
        return true
    }

    public func dequeue(
        now: Int,
        health: ControlLinkHealth,
        bulkTurn: (() -> Bool)? = nil
    ) -> ScheduledSend? {
        purgeExpired(now: now)
        if let urgent = pop(.legacyControl) ?? pop(.touch) { return urgent }
        if let realtimeHead = queues[.realtime]?.first {
            if interactiveGuardOpen(now: now), let guarded = pop(.interactive) {
                lastInteractiveGuard = now
                return guarded
            }
            if bulkGuardOpen(now: now, realtimeHead: realtimeHead),
               let bulk = takeBulk(health: health, bulkTurn: bulkTurn) {
                lastBulkGuard = now
                return bulk
            }
            return pop(.realtime)
        }
        return pop(.interactive) ?? takeBulk(health: health, bulkTurn: bulkTurn)
    }

    /// Dequeues and seals in one step so counter order equals wire order.
    public func drain<Sealed>(
        now: Int,
        health: ControlLinkHealth,
        limit: Int = .max,
        bulkTurn: (() -> Bool)? = nil,
        seal: (ScheduledSend) -> Sealed?
    ) -> [Sealed] {
        var sealed: [Sealed] = []
        while sealed.count < limit,
              let next = dequeue(now: now, health: health, bulkTurn: bulkTurn) {
            if let result = seal(next) { sealed.append(result) }
        }
        return sealed
    }

    private func pop(_ sendClass: SendClass) -> ScheduledSend? {
        guard queues[sendClass]?.isEmpty == false else { return nil }
        return queues[sendClass]?.removeFirst()
    }

    private func purgeExpired(now: Int) {
        for sendClass in SendClass.allCases {
            guard let waiting = queues[sendClass] else { continue }
            let alive = waiting.filter { $0.expiresAt.map { now < $0 } ?? true }
            expiredCount += waiting.count - alive.count
            queues[sendClass] = alive
        }
    }

    private func interactiveGuardOpen(now: Int) -> Bool {
        guard let head = queues[.interactive]?.first else { return false }
        return now - head.enqueuedAt >= config.interactiveGuardMs
            && lastInteractiveGuard.map { now - $0 >= config.interactiveGuardMs } ?? true
    }

    private func bulkGuardOpen(now: Int, realtimeHead: ScheduledSend) -> Bool {
        guard let head = queues[.bulk]?.first else { return false }
        return now - head.enqueuedAt >= config.bulkStarvationMs
            && now - realtimeHead.enqueuedAt <= config.bulkGuardRealtimeMaxWaitMs
            && lastBulkGuard.map { now - $0 >= config.bulkStarvationMs } ?? true
    }

    private func takeBulk(health: ControlLinkHealth, bulkTurn: (() -> Bool)?) -> ScheduledSend? {
        guard let head = queues[.bulk]?.first,
              health.bytesInFlight < config.highWaterBytes,
              health.oldestUnconfirmedVideoSendAge.map({ $0 < health.videoStallThreshold }) ?? true,
              bulkTurn?() ?? true
        else { return nil }
        return pop(head.sendClass)
    }
}

/// Maps a message to its scheduling class (Spec 029 section 2.10, "Class of a CTRL message").
public enum SendClassifier {
    public static func classify(
        _ message: ControlMessage,
        priority: ControlPriority?,
        streamClass: SendClass?,
        realtimeStreamOpen: Bool
    ) -> SendClass {
        if message.capabilityId == ControlCapabilityId.core {
            return classifyCore(message, streamClass: streamClass, realtimeStreamOpen: realtimeStreamOpen)
        }
        if message.flags.contains(.realtime), priority == .realtime { return .realtime }
        if message.flags.contains(.flowControlled) { return .bulk }
        if message.flags.contains(.endStream),
           priority == .bulk || streamClass == .bulk {
            return .bulk
        }
        return .interactive
    }

    private static func classifyCore(
        _ message: ControlMessage,
        streamClass: SendClass?,
        realtimeStreamOpen: Bool
    ) -> SendClass {
        switch message.messageType {
        case CoreMessageType.credit where message.streamId == 0:
            return realtimeStreamOpen ? .realtime : .interactive
        case CoreMessageType.credit, CoreMessageType.streamReset,
             CoreMessageType.streamClose, CoreMessageType.error:
            return message.streamId == 0 ? .interactive : streamClass ?? .interactive
        default:
            return .interactive
        }
    }
}
