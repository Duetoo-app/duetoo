import Foundation

/// Manager-shaped create → fail → retry without CoreGraphics.
///
/// Mirrors `VirtualDisplayManager.createDisplayDetailed`: gate exclusivity,
/// replace-key remove, attempt, drain + settle hook, second attempt, and
/// prompt release of retains when both attempts fail (Bean Round 6).
public final class VirtualDisplayCreateOrchestrator: @unchecked Sendable {
    public struct Attempt: Equatable, Sendable {
        public var ownedDisplayID: UInt32?
        public var failedDisplayID: UInt32?
        public var failureReason: String?
        public var retainToken: String?

        public init(
            ownedDisplayID: UInt32? = nil,
            failedDisplayID: UInt32? = nil,
            failureReason: String? = nil,
            retainToken: String? = nil
        ) {
            self.ownedDisplayID = ownedDisplayID
            self.failedDisplayID = failedDisplayID
            self.failureReason = failureReason
            self.retainToken = retainToken
        }

        public static func ok(_ id: UInt32, retain: String) -> Attempt {
            Attempt(ownedDisplayID: id, retainToken: retain)
        }

        public static func failed(
            _ reason: String,
            id: UInt32,
            retain: String
        ) -> Attempt {
            Attempt(
                failedDisplayID: id,
                failureReason: reason,
                retainToken: retain
            )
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

    /// Invoked during an in-progress create (simulates RunLoop re-entry).
    public var nestedWork: (() -> Void)?

    public var attemptHandler: (String, Int) -> Attempt = { _, _ in
        .failed("unset", id: 0, retain: "x")
    }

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
            _ = gate.deferIfBusy(
                .create(
                    key: key,
                    name: name,
                    width: width,
                    height: height,
                    scale: scale
                )
            )
            return Attempt(failureReason: "create already in progress")
        }

        removeNow(key: key)
        if panels.isEmpty {
            rememberBuiltInCalls += 1
        }

        let first = runAttempt(key: key, index: 0)
        nestedWork?()
        if first.ownedDisplayID != nil {
            finishCreate()
            return first
        }

        teardown.drainPendingRetains()
        settleAfterFailCalls += 1
        nestedWork?()
        let second = runAttempt(key: key, index: 1)
        if second.ownedDisplayID == nil {
            teardown.drainPendingRetains()
        }
        finishCreate()
        return second
    }

    public func remove(key: String) {
        if gate.deferIfBusy(.remove(key: key)) { return }
        removeNow(key: key)
    }

    public func reconcile() {
        if gate.deferIfBusy(.reconcile) { return }
    }

    public func runDeferred(
        _ ops: [VirtualDisplayOperationGate.DeferredOperation]
    ) {
        for op in ops {
            switch op {
            case let .create(key, name, width, height, scale):
                _ = create(
                    key: key,
                    name: name,
                    width: width,
                    height: height,
                    scale: scale
                )
            case .remove(let key):
                remove(key: key)
            case .removeAll:
                for key in Array(panels.keys) {
                    removeNow(key: key)
                }
            case .reconcile:
                reconcile()
            }
        }
    }

    private func finishCreate() {
        lastDeferredFromCreate = gate.endCreate()
    }

    private func removeNow(key: String) {
        removedKeys.append(key)
        guard let id = panels.removeValue(forKey: key) else { return }
        teardown.trackPending(displayID: id, key: key)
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

/// Hub acquire must not start a pipeline if create's display was released
/// mid-settle (Bean Round 6).
public enum DisplayPipelineAcquirePolicy {
    public static func shouldStartPipeline(
        createdDisplayID: UInt32?,
        stillOwnedDisplayID: UInt32?
    ) -> Bool {
        guard let createdDisplayID, let stillOwnedDisplayID else {
            return false
        }
        return createdDisplayID == stillOwnedDisplayID
    }
}
