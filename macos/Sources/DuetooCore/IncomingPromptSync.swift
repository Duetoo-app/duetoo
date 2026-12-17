import Foundation

/// Decides how the incoming-request UI must change after the policy moved.
public enum IncomingPromptSync {
    public enum Action: Equatable, Sendable {
        case none
        case show
        case dismiss
    }

    public static func action(
        visibleToken: ObjectIdentifier?,
        lastEmittedToken: ObjectIdentifier?
    ) -> Action {
        guard let visibleToken else {
            return lastEmittedToken == nil ? .none : .dismiss
        }
        return visibleToken == lastEmittedToken ? .none : .show
    }
}
