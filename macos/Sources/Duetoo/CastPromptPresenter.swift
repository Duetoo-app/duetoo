import AppKit
import DuetooCore

/// Small cast-consent prompt (Mac-first, Spec 024 Decision 6).
final class CastPromptPresenter {
    private var panel: NSPanel?

    func present(
        deviceName: String,
        onShow: @escaping (_ always: Bool) -> Void,
        onDecline: @escaping () -> Void
    ) {
        dismiss()
        let alert = NSAlert()
        alert.messageText = "\(deviceName) wants to show its screen on this Mac"
        alert.informativeText = "View only — this Mac cannot control the device."
        alert.addButton(withTitle: "Show")
        alert.addButton(withTitle: "Always allow from this device")
        alert.addButton(withTitle: "Not now")
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            onShow(false)
        case .alertSecondButtonReturn:
            onShow(true)
        default:
            onDecline()
        }
    }

    func dismiss() {
        panel?.close()
        panel = nil
    }
}
