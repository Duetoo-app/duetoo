import Foundation

/// When the host should start capture after authentication (FR-098).
public enum AutoStartTrigger: Equatable, Sendable {
    case codeOrQrApproved
    case trustedReconnect
    case unapproved
}

public enum AutoStartDecision: Equatable, Sendable {
    case start
    case none
}

public enum AutoStartPolicy {
    public static func decide(
        trigger: AutoStartTrigger,
        startStreamingImmediately: Bool,
        isStreaming: Bool
    ) -> AutoStartDecision {
        guard !isStreaming else { return .none }
        switch trigger {
        case .unapproved:
            return .none
        case .trustedReconnect:
            return .start
        case .codeOrQrApproved:
            return startStreamingImmediately ? .start : .none
        }
    }
}
