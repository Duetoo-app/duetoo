import CoreGraphics
import Foundation

/// Outcome of creating a Duetoo virtual display panel.
struct VirtualDisplayCreateResult: Equatable {
    var displayID: CGDirectDisplayID?
    var failureReason: String?

    static func ok(_ id: CGDirectDisplayID) -> VirtualDisplayCreateResult {
        VirtualDisplayCreateResult(displayID: id, failureReason: nil)
    }

    static func failed(_ reason: String) -> VirtualDisplayCreateResult {
        VirtualDisplayCreateResult(displayID: nil, failureReason: reason)
    }
}
