import Foundation

/// Manager-shaped create → fail → retry without CoreGraphics.
///
/// Mirrors `VirtualDisplayManager.createDisplayDetailed`: exclusive gate,
/// replace-key remove, attempt, drain + settle hook, second attempt, and
/// `.busy` (not `.failed`) when another create holds the gate (Bean Round 7).
public final class VirtualDisplayCreateOrchestrator: @unchecked Sendable {
    public struct Attempt: Equatable, Sendable {
        public var status: VirtualDisplayCreateStatus
        public var failedDisplayID: UInt32?
        public var retainToken: String?

        public init(
            status: VirtualDisplayCreateStatus,
            failedDisplayID: UInt32? = nil,
            retainToken: String? = nil
        ) {
            self.status = status
            self.failedDisplayID = failedDisplayID
            self.retainToken = retainToken
        }

        public var ownedDisplayID: UInt32? { status.displayID }
        public var isBusy: Bool { status.isBusy }
        public var failureReason: String? { status.failureReason }

        public static func ok(_ id: UInt32, retain: String) -> Attempt {
            Attempt(status: .ok(id), retainToken: retain)
        }

        public static func failed(
            _ reason: String,
            id: UInt32,
            retain: String
        ) -> Attempt {
            Attempt(
                status: .failed(reason),
                failedDisplayID: id,
                retainToken: retain
            )
        }

        public static var busy: Attempt {
            Attempt(status: .busy)
        }
    }

    public let gate = VirtualDisplayOperationGate()
    public let teardown = VirtualDisplayTeardownController()
    public private(set) var panels: [String: UInt32] = [:]
    public private(set) var rememberBuiltInCalls = 0
    public private(set) var settleAfterFailCalls = 0
    public private(set) var removedKeys: [String] = []
    public private(set) var lastDeferredFromCreate:
        [VirtualDisplayOperationGate.DeferredOperation] = []
    /// Exclusive ops that wait (remove settle / reconcile arrange).
    public private(set) var exclusiveWaitSessions = 0

    /// Invoked during an in-progress create (simulates RunLoop re-entry).
    public var nestedWork: (() -> Void)?

    public var attemptHandler: (String, Int) -> Attempt = { _, _ in
        .failed("unset", id: 0, retain: "x")
    }

    /// When remove settles, hold the exclusive gate (Bean Round 7 NB1).
    public var removeNeedsSettle = false

    public init() {}

    @discardableResult
    public func create(
        key: String,
        name: String = "panel",
        width: Int = 100,
        height: Int = 100,
        scale: Int = 1
    ) -> Attempt {
        if !gate.beginCreate() {
            // Do not enqueue a create — hub retries (Bean Round 7 B1).
            return .busy
        }
        defer {
            lastDeferredFromCreate = DisplayPipelineAcquirePolicy
                .deferredOpsSafeAfterCreate(gate.endCreate())
        }

        removeNow(key: key, holdExclusiveForSettle: false)
        if panels.isEmpty {
            rememberBuiltInCalls += 1
        }

        let first = runAttempt(key: key, index: 0)
        nestedWork?()
        if first.ownedDisplayID != nil {
            return first
        }

        teardown.drainPendingRetains()
        settleAfterFailCalls += 1
        nestedWork?()
        let second = runAttempt(key: key, index: 1)
        if second.ownedDisplayID == nil {
            teardown.drainPendingRetains()
        }
        return second
    }

    public func remove(key: String) {
        if gate.deferIfBusy(.remove(key: key)) { return }
        removeNow(key: key, holdExclusiveForSettle: removeNeedsSettle)
    }

    public func reconcile() {
        if gate.deferIfBusy(.reconcile) { return }
        // Reconcile may arrange with RunLoop waits — hold exclusive.
        guard gate.beginCreate() else {
            _ = gate.deferIfBusy(.reconcile)
            return
        }
        defer {
            _ = DisplayPipelineAcquirePolicy.deferredOpsSafeAfterCreate(
                gate.endCreate()
            )
        }
        exclusiveWaitSessions += 1
    }

    public func runDeferred(
        _ ops: [VirtualDisplayOperationGate.DeferredOperation]
    ) {
        let safe = DisplayPipelineAcquirePolicy.deferredOpsSafeAfterCreate(ops)
        for op in safe {
            switch op {
            case .create:
                break
            case .remove(let key):
                remove(key: key)
            case .removeAll:
                for key in Array(panels.keys) {
                    removeNow(key: key, holdExclusiveForSettle: false)
                }
            case .reconcile:
                reconcile()
            }
        }
    }

    private func removeNow(key: String, holdExclusiveForSettle: Bool) {
        removedKeys.append(key)
        guard let id = panels.removeValue(forKey: key) else { return }
        teardown.trackPending(displayID: id, key: key)
        guard holdExclusiveForSettle else { return }
        guard gate.beginCreate() else { return }
        defer {
            _ = DisplayPipelineAcquirePolicy.deferredOpsSafeAfterCreate(
                gate.endCreate()
            )
        }
        exclusiveWaitSessions += 1
    }

    private func runAttempt(key: String, index: Int) -> Attempt {
        let attempt = attemptHandler(key, index)
        if let id = attempt.ownedDisplayID {
            panels[key] = id
            teardown.markOwned(displayID: id, key: key)
            return attempt
        }
        if let failedID = attempt.failedDisplayID,
           let token = attempt.retainToken {
            teardown.trackFailure(
                displayID: failedID,
                key: key,
                retain: RetainBox(token)
            )
        }
        return attempt
    }

    private final class RetainBox: NSObject {
        let token: String
        init(_ token: String) { self.token = token }
    }
}

/// Hub-shaped acquire over the orchestrator (Bean Round 7 B1 / mid-create
/// disconnect). Busy → one retry. Capture bind requires source still bound
/// and panel still owned — otherwise no bind and no encode.
public final class HubAcquireSimulator: @unchecked Sendable {
    public let orch: VirtualDisplayCreateOrchestrator
    public private(set) var pipelines: [String: UInt32] = [:]
    public private(set) var alerts: [String] = []
    public private(set) var scheduledRetries: [String] = []
    public private(set) var captureBinds: [String] = []
    public private(set) var encodedFrames: [String] = []
    public private(set) var boundSources: Set<String> = []
    /// Invoked after create succeeds, before capture bind (inject release).
    public var betweenAcquireAndCapture: ((String) -> Void)?
    private var busyAttempts: [String: Int] = [:]
    private var pendingRetries: [() -> Void] = []

    public init(orch: VirtualDisplayCreateOrchestrator) {
        self.orch = orch
    }

    public func bindSource(_ key: String) {
        boundSources.insert(key)
    }

    public func releaseSource(_ key: String) {
        boundSources.remove(key)
        pipelines.removeValue(forKey: key)
        // Always tear down virtual — even when no pipeline yet (R7).
        orch.remove(key: key)
    }

    public func acquire(key: String) {
        if pipelines[key] != nil { return }
        let result = orch.create(key: key)
        if result.status.shouldRetryAcquire {
            let used = busyAttempts[key, default: 0]
            let budget = DisplayPipelineAcquirePolicy.busyRetryBudget(
                afterBusyAttempts: used
            )
            guard budget > 0 else {
                alerts.append("exhausted busy retries for \(key)")
                return
            }
            busyAttempts[key] = used + 1
            scheduledRetries.append(key)
            pendingRetries.append { [weak self] in
                self?.acquire(key: key)
            }
            return
        }
        if result.status.shouldAlertFailure {
            alerts.append(result.failureReason ?? "unknown")
            return
        }
        guard let id = result.ownedDisplayID else { return }
        betweenAcquireAndCapture?(key)
        guard DisplayPipelineAcquirePolicy.shouldBindCapture(
            sourceStillBound: boundSources.contains(key),
            createdDisplayID: id,
            stillOwnedDisplayID: orch.panels[key]
        ) else {
            return
        }
        captureBinds.append(key)
        pipelines[key] = id
        encodedFrames.append(key)
        busyAttempts[key] = 0
    }

    /// Flush async busy-retries (as `DispatchQueue.main.async` would after
    /// the outer create returns).
    public func flushRetries() {
        let batch = pendingRetries
        pendingRetries.removeAll()
        for work in batch {
            work()
        }
        if !pendingRetries.isEmpty {
            flushRetries()
        }
    }
}
