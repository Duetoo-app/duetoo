import Foundation

public enum ControlSide: Equatable, Sendable {
    case host
    case device
}

/// Tunable bounds for one channel (Spec 029 section 2.9, all `[TUNE]`).
public struct ControlChannelConfig: Equatable, Sendable {
    public var capsTimeoutMs = 5_000
    public var halfCloseGraceMs = 5_000
    public var violationLimit = 5
    public var violationWindowMs = 30_000
    public var deniedLimit = 3
    public var deniedWindowMs = 60_000
    public var rateBurst = 50
    public var ratePerSecond = 100
    public var rateErrorIntervalMs = 1_000
    public var maxNonFlowBody = 4_096

    public static let standard = ControlChannelConfig()

    public init() {}
}

public enum ControlChannelFailure: Equatable, Sendable {
    case capsTimeout
    case coreMissing
    case coreParams
    case violations
}

public enum ControlChannelState: Equatable, Sendable {
    case off
    case awaitPeerCaps
    case ready
    case failed(ControlChannelFailure)
}

public enum ControlStreamOrigin: Equatable, Sendable {
    case local
    case remote
}

public enum ControlPolicyDirection: Equatable, Sendable {
    case inbound
    case outbound
}

public enum ControlUnavailable: String, Error, Equatable, Sendable {
    case notReady
    case failed
    case notNegotiated
    case notPermitted
    case queueFull
    case noCredit
    case streamLimit
    case invalid
}

public enum ControlSendResult: Equatable, Sendable {
    case queued
    case unavailable(ControlUnavailable)
}

/// Everything the channel asks its owner to do, in order.
public enum ControlAction: Equatable, Sendable {
    case send(ControlMessage)
    case deliver(ControlMessage)
    case pong(UInt32)
    case peerError(ControlErrorBody, streamId: UInt32)
    case streamReset(
        streamId: UInt32,
        capabilityId: UInt16,
        code: UInt16,
        origin: ControlStreamOrigin
    )
    case negotiated(ControlNegotiation)
    case stateChanged(ControlChannelState)
}

struct ControlStream {
    var capabilityId: UInt16
    var realtime: Bool
    var openedLocally: Bool
    var localOpen = true
    var remoteOpen = true
    var remoteClosedAt: Int?
    var sendWindow: CreditWindow
    var receiveWindow: CreditWindow
    var unread: UInt32 = 0

    var slotHeld: Bool { localOpen || remoteOpen }
}

/// Pure per-session control channel state machine (Spec 029 sections 2.4 to 2.9).
///
/// It performs no I/O and reads no clock: the owner feeds decrypted plaintext
/// and the current time in milliseconds, then drains the resulting actions.
/// Not thread safe; the owner serializes access (the session queue).
public final class ControlChannel {
    public let side: ControlSide
    public let config: ControlChannelConfig
    public let localCaps: CapsMessage
    public let localParams: ControlCoreParams
    public var policyAllows: (UInt16, ControlPolicyDirection) -> Bool = { _, _ in true }
    public internal(set) var state: ControlChannelState = .off
    public internal(set) var negotiation: ControlNegotiation?

    var peerCore = ControlCoreParams.defaults
    var streams: [UInt32: ControlStream] = [:]
    var highestPeerId: UInt32 = 0
    var highestLocalSent: UInt32 = 0
    var nextLocalId: UInt32
    var connectionSend = CreditWindow(0)
    var connectionReceive = CreditWindow(0)
    var bucket: TokenBucket
    var violations: [Int] = []
    var denials: [UInt16: [Int]] = [:]
    var capsDeadline: Int?
    var sentRevisionError = false
    var lastRateErrorAt: Int?
    var lastOpenedStream: UInt32?
    var actions: [ControlAction] = []

    public init(
        side: ControlSide,
        localCaps: CapsMessage,
        config: ControlChannelConfig = .standard
    ) {
        self.side = side
        self.localCaps = localCaps
        self.config = config
        let core = localCaps.entries.first { $0.id == ControlCapabilityId.core }
        localParams = core.flatMap { ControlCoreParams.decode($0.params) } ?? .defaults
        nextLocalId = side == .host ? 2 : 1
        bucket = TokenBucket(
            burst: config.rateBurst,
            perSecond: config.ratePerSecond
        )
    }

    /// Returns and clears the pending actions.
    public func drain() -> [ControlAction] {
        defer { actions.removeAll() }
        return actions
    }

    /// Host sends `CAPS`; the device waits for the host's.
    public func start(now: Int) {
        guard state == .off else { return }
        state = .awaitPeerCaps
        guard side == .host else { return }
        capsDeadline = now + config.capsTimeoutMs
        sendCaps()
    }

    public func violationCount(now: Int) -> Int {
        pruneViolations(now: now)
        return violations.count
    }

    public func streamIsRealtime(_ streamId: UInt32) -> Bool? {
        streams[streamId]?.realtime
    }

    /// Reserves the next id of this side's parity (host even, device odd).
    public func allocateStreamId() -> UInt32 {
        defer { nextLocalId += 2 }
        return nextLocalId
    }

    public func sendPing(token: UInt32) {
        guard state == .ready else { return }
        actions.append(.send(.ping(token: token)))
    }

    /// Advances timers: the `CAPS` timeout and the half-close backstop.
    public func tick(now: Int) {
        if state == .awaitPeerCaps, let deadline = capsDeadline, now >= deadline {
            fail(.capsTimeout)
        }
        guard state == .ready else { return }
        let due = streams.filter { _, stream in
            guard stream.localOpen, let closedAt = stream.remoteClosedAt else { return false }
            return now - closedAt >= config.halfCloseGraceMs
        }
        for id in due.keys.sorted() { closeStream(id) }
    }

    func sendCaps() {
        let body = localCaps.encode() ?? Data()
        actions.append(.send(ControlMessage(
            flags: [.mustUnderstand],
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.caps,
            body: body
        )))
    }

    func fail(_ failure: ControlChannelFailure) {
        if case .failed = state { return }
        state = .failed(failure)
        actions.append(.stateChanged(state))
    }
}

/// Integer token bucket: 1000 units per message, refilled by elapsed time.
struct TokenBucket {
    private let capacity: Int
    private let refillPerMs: Int
    private var tokens: Int
    private var lastMs: Int?

    init(burst: Int, perSecond: Int) {
        capacity = burst * 1_000
        refillPerMs = perSecond
        tokens = capacity
    }

    mutating func take(now: Int) -> Bool {
        if let last = lastMs {
            tokens = min(capacity, tokens + max(0, now - last) * refillPerMs)
        }
        lastMs = now
        guard tokens >= 1_000 else { return false }
        tokens -= 1_000
        return true
    }
}
