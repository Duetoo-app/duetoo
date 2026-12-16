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
///
/// Round 8: uses real `CaptureStartDecision` (same Core type as
/// `ScreenCaptureManager`) so release-during-deferred-setup cannot bind or
/// encode — HubAcquireSimulator is not a second decision path.
public final class HubAcquireSimulator: @unchecked Sendable {
    public let orch: VirtualDisplayCreateOrchestrator
    public private(set) var pipelines: [String: UInt32] = [:]
    public private(set) var alerts: [String] = []
    public private(set) var scheduledRetries: [String] = []
    public private(set) var captureBinds: [String] = []
    public private(set) var encodedFrames: [String] = []
    public private(set) var boundSources: Set<String> = []
    public private(set) var captureDecisions: [String: CaptureStartDecision] = [:]
    /// Invoked after create succeeds, before capture bind (inject release).
    public var betweenAcquireAndCapture: ((String) -> Void)?
    /// Invoked after beginStart, before bind — models SCShareableContent await.
    public var betweenStartAndBind: ((String) -> Void)?
    private var busyAttempts: [String: Int] = [:]

    public init(orch: VirtualDisplayCreateOrchestrator) {
        self.orch = orch
    }

    public func bindSource(_ key: String) {
        boundSources.insert(key)
    }

    public func releaseSource(_ key: String) {
        boundSources.remove(key)
        pipelines.removeValue(forKey: key)
        // Sync-invalidate like Hub → ScreenCaptureManager.invalidatePendingStart.
        if var decision = captureDecisions[key] {
            decision.requestStop()
            captureDecisions[key] = decision
        }
        // Always tear down virtual — even when no pipeline yet (R7).
        orch.remove(key: key)
    }

    public func acquire(key: String) {
        if pipelines[key] != nil { return }
        guard DisplayPipelineAcquirePolicy.shouldAcquire(
            sourceStillBound: boundSources.contains(key)
        ) else {
            return
        }
        let result = orch.create(key: key)
        if result.status.shouldRetryAcquire {
            scheduleBusyRetry(key: key)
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
        bindCaptureWithDecision(key: key, displayID: id)
    }

    private func scheduleBusyRetry(key: String) {
        let used = busyAttempts[key, default: 0]
        _ = DisplayPipelineBusyRetry.enqueue(
            sourceStillBound: boundSources.contains(key),
            afterBusyAttempts: used,
            handlers: DisplayPipelineBusyRetry.Handlers(
                scheduleWhenIdle: { [weak self] work in
                    guard let self else { return }
                    self.scheduledRetries.append(key)
                    self.orch.gate.whenIdle(work)
                },
                onRetry: { [weak self] in
                    guard let self else { return }
                    self.busyAttempts[key] = used + 1
                    self.acquire(key: key)
                },
                onGiveUp: { [weak self] in
                    self?.alerts.append("exhausted busy retries for \(key)")
                },
                onSkipUnbound: {}
            )
        )
    }

    private func bindCaptureWithDecision(key: String, displayID: UInt32) {
        var decision = CaptureStartDecision()
        let generation = decision.beginStart()
        captureDecisions[key] = decision
        betweenStartAndBind?(key)
        decision = captureDecisions[key] ?? decision
        guard decision.shouldContinueSetup(generation: generation) else {
            captureDecisions[key] = decision
            return
        }
        captureBinds.append(key)
        guard decision.shouldPublish(generation: generation) else {
            captureDecisions[key] = decision
            return
        }
        decision.markPublished(generation: generation)
        captureDecisions[key] = decision
        pipelines[key] = displayID
        if decision.shouldAcceptFrames() {
            encodedFrames.append(key)
        }
        busyAttempts[key] = 0
    }

    /// Legacy helper — gate-idle waiters now fire from `endExclusive`.
    /// Kept for tests that force a drain while still exclusive (must no-op).
    public func flushRetries() {
        // Intentionally empty: retries are gate.whenIdle waiters.
        // Calling this mid-create must not run acquires (Bean Round 8 B1).
    }
}
