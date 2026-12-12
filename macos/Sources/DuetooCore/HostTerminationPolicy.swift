import Foundation

/// How the host process was asked to quit.
public enum TerminationPath: Equatable {
    /// Menu Quit / Cmd+Q / AppleEvent — AppKit `terminate` + reply.
    case appKitQuit
    /// SIGTERM / SIGINT — must not enter `NSApp.terminate` (nested runloop).
    case unixSignal
}

/// How teardown finishes after effects are applied.
public enum TerminationExitKind: Equatable {
    case replyToTerminate
    case processExit
}

/// Pure coordinator for host quit: idempotent begin/complete and the
/// exit strategy per path. Watchdog timing is a constant for GCD schedulers.
public struct HostTerminationPolicy: Equatable {
    public static let watchdogSeconds: Double = 3
    public static let captureStopTimeoutSeconds: Double = 2

    public enum BeginResult: Equatable {
        case start(path: TerminationPath, exitKind: TerminationExitKind)
        case alreadyInProgress
        case alreadyCompleted
    }

    private var inProgress = false
    private var completed = false
    private var activePath: TerminationPath?

    public init() {}

    public static func exitKind(for path: TerminationPath) -> TerminationExitKind {
        switch path {
        case .appKitQuit: return .replyToTerminate
        case .unixSignal: return .processExit
        }
    }

    public mutating func begin(_ path: TerminationPath) -> BeginResult {
        if completed { return .alreadyCompleted }
        if inProgress { return .alreadyInProgress }
        inProgress = true
        activePath = path
        return .start(path: path, exitKind: Self.exitKind(for: path))
    }

    public mutating func markComplete() {
        completed = true
        inProgress = false
    }

    public var isComplete: Bool { completed }
    public var isInProgress: Bool { inProgress }
    public var path: TerminationPath? { activePath }
}
