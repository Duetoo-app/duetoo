import Foundation

/// Outcome of a virtual-display create attempt (Bean Round 7).
///
/// `.busy` is distinct from `.failed`: the hub must retry acquire once the
/// exclusive gate clears — not alert or leave an orphan panel.
public enum VirtualDisplayCreateStatus: Equatable, Sendable {
    case ok(UInt32)
    case failed(String)
    case busy

    public var displayID: UInt32? {
        if case .ok(let id) = self { return id }
        return nil
    }

    public var failureReason: String? {
        if case .failed(let reason) = self { return reason }
        return nil
    }

    public var isBusy: Bool {
        if case .busy = self { return true }
        return false
    }

    public var shouldAlertFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    public var shouldRetryAcquire: Bool {
        isBusy
    }
}

/// Hub acquire decisions for create outcomes (testable without AppKit).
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

    /// After a `.busy` create, allow several gate-idle retries (~settle window)
    /// before giving up (Bean Round 8 B1).
    public static func busyRetryBudget(afterBusyAttempts: Int) -> Int {
        max(0, 8 - afterBusyAttempts)
    }

    /// Skip create/retry when the device already unbound (Bean Round 8 c).
    public static func shouldAcquire(sourceStillBound: Bool) -> Bool {
        sourceStillBound
    }

    /// Deferred ops run after exclusive create must not auto-create panels
    /// (hub owns retry). Only remove / reconcile / removeAll.
    public static func deferredOpsSafeAfterCreate(
        _ ops: [VirtualDisplayOperationGate.DeferredOperation]
    ) -> [VirtualDisplayOperationGate.DeferredOperation] {
        ops.filter {
            switch $0 {
            case .create: return false
            case .remove, .removeAll, .reconcile: return true
            }
        }
    }

    /// Before capture bind/encode: device must still be bound and the create
    /// id must still be owned (Bean Round 7 mid-create disconnect).
    public static func shouldBindCapture(
        sourceStillBound: Bool,
        createdDisplayID: UInt32?,
        stillOwnedDisplayID: UInt32?
    ) -> Bool {
        sourceStillBound
            && shouldStartPipeline(
                createdDisplayID: createdDisplayID,
                stillOwnedDisplayID: stillOwnedDisplayID
            )
    }
}
