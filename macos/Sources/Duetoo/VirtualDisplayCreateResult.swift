import CoreGraphics
import Foundation
import DuetooCore

/// Outcome of creating a Duetoo virtual display panel.
struct VirtualDisplayCreateResult: Equatable {
    var displayID: CGDirectDisplayID?
    var failureReason: String?
    var isBusy: Bool

    static func ok(_ id: CGDirectDisplayID) -> VirtualDisplayCreateResult {
        VirtualDisplayCreateResult(
            displayID: id,
            failureReason: nil,
            isBusy: false
        )
    }

    static func failed(_ reason: String) -> VirtualDisplayCreateResult {
        VirtualDisplayCreateResult(
            displayID: nil,
            failureReason: reason,
            isBusy: false
        )
    }

    static var busy: VirtualDisplayCreateResult {
        VirtualDisplayCreateResult(
            displayID: nil,
            failureReason: nil,
            isBusy: true
        )
    }

    var status: VirtualDisplayCreateStatus {
        if isBusy { return .busy }
        if let displayID { return .ok(UInt32(displayID)) }
        return .failed(failureReason ?? "unknown error")
    }
}
