import Cocoa
import DuetooCore

struct StatusMenuActions {
    let stopStreaming: Selector
    let startMatched: Selector
    let startHiDPI: Selector
    let showQRCode: Selector
    let showAbout: Selector
    let quit: Selector
    /// Spec 013 Decision 5 — debug/QA latency probe toggle (nil hides item).
    let toggleLatencyProbe: Selector?
}

enum StatusMenuBuilder {
    static func build(
        isStreaming: Bool,
        plan: DisplayPlan,
        actions: StatusMenuActions,
        latencyProbeEnabled: Bool = false
    ) -> NSMenu {
        let menu = NSMenu()
        if isStreaming {
            appendStreamingItems(menu, actions: actions)
        } else {
            appendIdleItems(menu, plan: plan, actions: actions)
        }
        if let toggle = actions.toggleLatencyProbe {
            menu.addItem(NSMenuItem.separator())
            let title = latencyProbeEnabled
                ? "Latency Probe: On"
                : "Latency Probe: Off"
            menu.addItem(NSMenuItem(title: title, action: toggle, keyEquivalent: ""))
        }
        menu.addItem(NSMenuItem.separator())
        menu.addItem(
            NSMenuItem(title: "About", action: actions.showAbout, keyEquivalent: "")
        )
        menu.addItem(
            NSMenuItem(title: "Quit", action: actions.quit, keyEquivalent: "q")
        )
        return menu
    }

    private static func appendStreamingItems(
        _ menu: NSMenu,
        actions: StatusMenuActions
    ) {
        menu.addItem(
            NSMenuItem(
                title: "Stop Streaming",
                action: actions.stopStreaming,
                keyEquivalent: ""
            )
        )
        if let ip = HostSupport.localIPAddress() {
            let ipItem = NSMenuItem(
                title: "IP: \(ip):7100",
                action: nil,
                keyEquivalent: ""
            )
            ipItem.isEnabled = false
            menu.addItem(ipItem)
        }
        menu.addItem(
            NSMenuItem(
                title: "Show QR Code",
                action: actions.showQRCode,
                keyEquivalent: ""
            )
        )
    }

    private static func appendIdleItems(
        _ menu: NSMenu,
        plan: DisplayPlan,
        actions: StatusMenuActions
    ) {
        menu.addItem(
            NSMenuItem(
                title: "Start Streaming (\(plan.pixelWidth)x\(plan.pixelHeight))",
                action: actions.startMatched,
                keyEquivalent: ""
            )
        )
        menu.addItem(
            NSMenuItem(
                title: "Start Streaming (1280x800 HiDPI)",
                action: actions.startHiDPI,
                keyEquivalent: ""
            )
        )
    }
}
