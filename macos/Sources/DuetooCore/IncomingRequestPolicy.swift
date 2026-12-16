import Foundation

/// Spam-protected incoming-connection prompt decisions (FR-078).
public enum IncomingAdmission: Equatable, Sendable {
    case showPrompt
    case enqueue
    case rejectPaused
    case rejectBusy
    case rejectRateLimited
}

public struct IncomingPromptSnapshot: Equatable, Sendable {
    public var deviceId: Data
    public var name: String
    public var address: String
    public var transport: DeviceTransport
    public var sessionToken: ObjectIdentifier
    public var deadlineNanos: UInt64
    public var queuedCount: Int

    public init(
        deviceId: Data,
        name: String,
        address: String,
        transport: DeviceTransport,
        sessionToken: ObjectIdentifier,
        deadlineNanos: UInt64,
        queuedCount: Int
    ) {
        self.deviceId = deviceId
        self.name = name
        self.address = address
        self.transport = transport
        self.sessionToken = sessionToken
        self.deadlineNanos = deadlineNanos
        self.queuedCount = queuedCount
    }
}

public final class IncomingRequestPolicy {
    public private(set) var isPaused: Bool
    private let limits: PairingLimits
    private var visible: IncomingPromptSnapshot?
    private var queue: [IncomingPromptSnapshot] = []
    private var declineUntil: [String: UInt64] = [:]
    private var declineStreak: [String: Int] = [:]
    private var promptShownAt: [UInt64] = []

    public init(limits: PairingLimits = .default, paused: Bool = false) {
        self.limits = limits
        self.isPaused = paused
    }

    public var visiblePrompt: IncomingPromptSnapshot? { visible }
    public var queuedCount: Int { queue.count }
    public var hasVisiblePrompt: Bool { visible != nil }

    public func setPaused(_ paused: Bool) {
        isPaused = paused
    }

    // Spam gate needs device + network + session identity together.
    // swiftlint:disable:next function_parameter_count
    public func admitUnknown(
        deviceId: Data,
        name: String,
        address: String,
        transport: DeviceTransport,
        sessionToken: ObjectIdentifier,
        now: UInt64
    ) -> IncomingAdmission {
        prunePromptWindow(now: now)
        if isPaused { return .rejectPaused }

        let deviceKey = hex(deviceId)
        if isDeclineBlocked(key: address, now: now)
            || isDeclineBlocked(key: deviceKey, now: now) {
            return .rejectRateLimited
        }
        if promptShownAt.count >= limits.incomingPromptRateMax {
            return .rejectRateLimited
        }

        let entry = IncomingPromptSnapshot(
            deviceId: deviceId,
            name: name,
            address: address,
            transport: transport,
            sessionToken: sessionToken,
            deadlineNanos: now &+ limits.incomingPromptTimeoutSeconds * 1_000_000_000,
            queuedCount: 0
        )

        if visible == nil {
            visible = entry
            promptShownAt.append(now)
            return .showPrompt
        }
        if queue.count >= limits.incomingQueueMax {
            return .rejectBusy
        }
        var queued = entry
        queued = IncomingPromptSnapshot(
            deviceId: entry.deviceId,
            name: entry.name,
            address: entry.address,
            transport: entry.transport,
            sessionToken: entry.sessionToken,
            deadlineNanos: now &+ limits.incomingQueueWaitSeconds * 1_000_000_000,
            queuedCount: queue.count + 1
        )
        queue.append(queued)
        return .enqueue
    }

    @discardableResult
    public func acceptVisible(now: UInt64) -> IncomingPromptSnapshot? {
        _ = now
        guard let current = visible else { return nil }
        visible = dequeueNext(now: now)
        return current
    }

    @discardableResult
    public func declineVisible(now: UInt64) -> IncomingPromptSnapshot? {
        guard let current = visible else { return nil }
        recordDecline(address: current.address, deviceId: current.deviceId, now: now)
        visible = dequeueNext(now: now)
        return current
    }

    @discardableResult
    public func timeoutVisible(now: UInt64) -> IncomingPromptSnapshot? {
        guard let current = visible, now >= current.deadlineNanos else { return nil }
        recordDecline(address: current.address, deviceId: current.deviceId, now: now)
        visible = dequeueNext(now: now)
        return current
    }

    public func remove(
        sessionToken: ObjectIdentifier,
        now: UInt64
    ) {
        if visible?.sessionToken == sessionToken {
            visible = dequeueNext(now: now)
            return
        }
        queue.removeAll { $0.sessionToken == sessionToken }
    }

    /// Drops visible/queued entries whose session is no longer live.
    ///
    /// A closed socket is not a Decline: no cooldown is recorded. When the
    /// visible entry is dead the next live queued entry is promoted.
    @discardableResult
    public func pruneDead(
        liveTokens: Set<ObjectIdentifier>,
        now: UInt64
    ) -> [IncomingPromptSnapshot] {
        var removed = queue.filter { !liveTokens.contains($0.sessionToken) }
        queue.removeAll { !liveTokens.contains($0.sessionToken) }
        if let current = visible, !liveTokens.contains(current.sessionToken) {
            removed.insert(current, at: 0)
            visible = dequeueNext(now: now)
        }
        return removed
    }

    public func tick(now: UInt64) -> [IncomingPromptSnapshot] {
        var expired: [IncomingPromptSnapshot] = []
        if let timed = timeoutVisible(now: now) {
            expired.append(timed)
        }
        var kept: [IncomingPromptSnapshot] = []
        for entry in queue {
            if now >= entry.deadlineNanos {
                expired.append(entry)
            } else {
                kept.append(entry)
            }
        }
        queue = kept
        return expired
    }

    public func recordApproved(address: String, deviceId: Data) {
        declineUntil.removeValue(forKey: address)
        declineStreak.removeValue(forKey: address)
        let deviceKey = hex(deviceId)
        declineUntil.removeValue(forKey: deviceKey)
        declineStreak.removeValue(forKey: deviceKey)
    }

    private func dequeueNext(now: UInt64) -> IncomingPromptSnapshot? {
        guard !queue.isEmpty else { return nil }
        var next = queue.removeFirst()
        next = IncomingPromptSnapshot(
            deviceId: next.deviceId,
            name: next.name,
            address: next.address,
            transport: next.transport,
            sessionToken: next.sessionToken,
            deadlineNanos: now &+ limits.incomingPromptTimeoutSeconds * 1_000_000_000,
            queuedCount: queue.count
        )
        promptShownAt.append(now)
        return next
    }

    private func recordDecline(address: String, deviceId: Data, now: UInt64) {
        applyCooldown(key: address, now: now)
        applyCooldown(key: hex(deviceId), now: now)
    }

    private func applyCooldown(key: String, now: UInt64) {
        let streak = (declineStreak[key] ?? 0) + 1
        declineStreak[key] = streak
        var seconds = limits.incomingDeclineCooldownSeconds
        for _ in 1..<streak {
            seconds = min(seconds &* 2, limits.maxLockoutSeconds)
        }
        declineUntil[key] = now &+ seconds * 1_000_000_000
    }

    private func isDeclineBlocked(key: String, now: UInt64) -> Bool {
        if let until = declineUntil[key], now < until { return true }
        declineUntil.removeValue(forKey: key)
        return false
    }

    private func prunePromptWindow(now: UInt64) {
        let window = limits.incomingPromptRateWindowSeconds * 1_000_000_000
        promptShownAt.removeAll { now &- $0 >= window }
    }

    private func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
