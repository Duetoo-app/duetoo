import Foundation

/// Serializes virtual-display create against remove / reconcile / nested create.
///
/// `DisplaySettle.wait` pumps the main RunLoop, so GCD main work (hub release,
/// second acquire, trailing reconcile) can re-enter `VirtualDisplayManager`
/// mid-create. An in-progress create must defer those ops until it finishes
/// (Bean Round 6).
public final class VirtualDisplayOperationGate: @unchecked Sendable {
    public enum DeferredOperation: Equatable, Sendable {
        case create(
            key: String,
            name: String,
            width: Int,
            height: Int,
            scale: Int
        )
        case remove(key: String)
        case removeAll
        case reconcile
    }

    private var createInProgress = false
    private var deferred: [DeferredOperation] = []
    private var idleWaiters: [() -> Void] = []

    public init() {}

    public var isCreateInProgress: Bool { createInProgress }
    public var deferredOperations: [DeferredOperation] { deferred }
    public var idleWaiterCount: Int { idleWaiters.count }

    /// Begin an exclusive create/wait session. Returns `false` when one is
    /// already running (caller returns `.busy` or `deferIfBusy`).
    @discardableResult
    public func beginCreate() -> Bool {
        beginExclusive()
    }

    /// Exclusive session for any RunLoop-waiting op (create, remove settle,
    /// reconcile arrange — Bean Round 7 NB1).
    @discardableResult
    public func beginExclusive() -> Bool {
        if createInProgress { return false }
        createInProgress = true
        return true
    }

    /// End the exclusive session and return ops that arrived while busy.
    public func endCreate() -> [DeferredOperation] {
        endExclusive()
    }

    public func endExclusive() -> [DeferredOperation] {
        createInProgress = false
        let pending = deferred
        deferred.removeAll()
        let waiters = idleWaiters
        idleWaiters.removeAll()
        for waiter in waiters {
            waiter()
        }
        return pending
    }

    /// Run `work` now if idle; otherwise after the next `endExclusive`
    /// (Bean Round 8 B1 — busy acquire retries must not race mid-create).
    public func whenIdle(_ work: @escaping () -> Void) {
        if createInProgress {
            idleWaiters.append(work)
            return
        }
        work()
    }

    /// When create is in progress, enqueue `op` and return `true` (do not run
    /// it now). When idle, return `false` (caller runs immediately).
    @discardableResult
    public func deferIfBusy(_ op: DeferredOperation) -> Bool {
        guard createInProgress else { return false }
        deferred.append(op)
        return true
    }
}
