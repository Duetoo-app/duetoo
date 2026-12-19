import Foundation

/// Shared busy-acquire retry policy for `DisplayPipelineHub` and tests.
///
/// Retries must wait for `VirtualDisplayOperationGate.whenIdle` — a bare
/// `DispatchQueue.main.async` can re-enter during `DisplaySettle.wait` and
/// burn the budget with another `.busy` (Bean Round 8 B1).
public enum DisplayPipelineBusyRetry {
    public enum Action: Equatable, Sendable {
        case skipUnbound
        case giveUp
        case scheduleWhenIdle
    }

    /// Callbacks for `enqueue` (keeps parameter count under SwiftLint).
    public struct Handlers {
        public let scheduleWhenIdle: (@escaping () -> Void) -> Void
        public let onRetry: () -> Void
        public let onGiveUp: () -> Void
        public let onSkipUnbound: () -> Void

        public init(
            scheduleWhenIdle: @escaping (@escaping () -> Void) -> Void,
            onRetry: @escaping () -> Void,
            onGiveUp: @escaping () -> Void,
            onSkipUnbound: @escaping () -> Void
        ) {
            self.scheduleWhenIdle = scheduleWhenIdle
            self.onRetry = onRetry
            self.onGiveUp = onGiveUp
            self.onSkipUnbound = onSkipUnbound
        }
    }

    public static func action(
        sourceStillBound: Bool,
        afterBusyAttempts: Int
    ) -> Action {
        guard DisplayPipelineAcquirePolicy.shouldAcquire(
            sourceStillBound: sourceStillBound
        ) else {
            return .skipUnbound
        }
        let budget = DisplayPipelineAcquirePolicy.busyRetryBudget(
            afterBusyAttempts: afterBusyAttempts
        )
        guard budget > 0 else { return .giveUp }
        return .scheduleWhenIdle
    }

    /// Enqueue `onRetry` via `scheduleWhenIdle` (gate.whenIdle), or invoke
    /// give-up / unbound handlers. Returns the chosen action.
    @discardableResult
    public static func enqueue(
        sourceStillBound: Bool,
        afterBusyAttempts: Int,
        handlers: Handlers
    ) -> Action {
        let chosen = action(
            sourceStillBound: sourceStillBound,
            afterBusyAttempts: afterBusyAttempts
        )
        switch chosen {
        case .skipUnbound:
            handlers.onSkipUnbound()
        case .giveUp:
            handlers.onGiveUp()
        case .scheduleWhenIdle:
            handlers.scheduleWhenIdle(handlers.onRetry)
        }
        return chosen
    }
}
