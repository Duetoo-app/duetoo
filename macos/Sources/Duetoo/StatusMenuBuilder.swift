import Cocoa
import DuetooCore

enum StatusMenuItemTag {
    /// Tags the "Pair New Device…" item for in-place countdown updates.
    static let pairNewDevice = 710_012
    static let pauseIncoming = 710_013
}

struct StatusMenuActions {
    let stopStreaming: Selector
    let startMatched: Selector
    let startHiDPI: Selector
    let showQRCode: Selector
    let showAbout: Selector
    let quit: Selector
    let pairNewDevice: Selector
    let pauseIncomingRequests: Selector
    let deviceAction: Selector
    /// Spec 013 Decision 5 — debug/QA latency probe toggle (nil hides item).
    let toggleLatencyProbe: Selector?
    /// Spec 016 Decision 6 — quality preset (applies on next stream start).
    let setQualityPreset: Selector?
    /// Spec 021 — opens the File Drop panel (nil hides item).
    let showFileDrop: Selector?
    /// Spec 030 — opens and focuses the Main Control Center Window (⌘O).
    let openControlCenter: Selector?
}

struct StatusMenuModel {
    var isStreaming: Bool
    var plan: DisplayPlan
    var deviceRows: [DeviceRow]
    var pairingWindowSeconds: UInt64
    var keychainNotice: String?
    var incomingRequestsPaused: Bool = false
    var latencyProbeEnabled: Bool = false
    var qualityPreset: QualityPreset = .balanced
}

enum StatusMenuBuilder {
    static func build(
        model: StatusMenuModel,
        actions: StatusMenuActions
    ) -> NSMenu {
        let isStreaming = model.isStreaming
        let plan = model.plan
        let deviceRows = model.deviceRows
        let pairingWindowSeconds = model.pairingWindowSeconds
        let keychainNotice = model.keychainNotice
        let incomingPaused = model.incomingRequestsPaused
        let menu = NSMenu()
        appendOpenControlCenter(menu, actions: actions)
        if isStreaming {
            appendStreamingItems(menu, actions: actions)
        } else {
            appendIdleItems(menu, plan: plan, actions: actions)
        }
        appendQualityItems(menu, model: model, actions: actions)
        appendLatencyProbeItem(menu, model: model, actions: actions)
        if let showFileDrop = actions.showFileDrop {
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: "File Drop…", action: showFileDrop, keyEquivalent: ""))
        }
        menu.addItem(NSMenuItem.separator())
        appendDevices(
            menu,
            rows: deviceRows,
            pairingWindowSeconds: pairingWindowSeconds,
            keychainNotice: keychainNotice,
            actions: actions
        )
        menu.addItem(NSMenuItem.separator())
        let pauseItem = NSMenuItem(
            title: "Pause incoming requests",
            action: actions.pauseIncomingRequests,
            keyEquivalent: ""
        )
        pauseItem.tag = StatusMenuItemTag.pauseIncoming
        pauseItem.state = incomingPaused ? .on : .off
        menu.addItem(pauseItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "About", action: actions.showAbout, keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Quit", action: actions.quit, keyEquivalent: "q"))
        return menu
    }

    private static func appendOpenControlCenter(
        _ menu: NSMenu,
        actions: StatusMenuActions
    ) {
        guard let openControlCenter = actions.openControlCenter else { return }
        let openItem = NSMenuItem(
            title: "Open Duetoo",
            action: openControlCenter,
            keyEquivalent: "o"
        )
        openItem.keyEquivalentModifierMask = [.command]
        menu.addItem(openItem)
        menu.addItem(NSMenuItem.separator())
    }

    private static func appendQualityItems(
        _ menu: NSMenu,
        model: StatusMenuModel,
        actions: StatusMenuActions
    ) {
        guard let setQuality = actions.setQualityPreset else { return }
        menu.addItem(NSMenuItem.separator())
        let quality = NSMenuItem(
            title: "Quality: \(model.qualityPreset.menuTitle)",
            action: nil,
            keyEquivalent: ""
        )
        let submenu = NSMenu()
        for preset in QualityPreset.allCases {
            let item = NSMenuItem(
                title: preset.menuTitle,
                action: setQuality,
                keyEquivalent: ""
            )
            item.representedObject = preset.rawValue
            if preset == model.qualityPreset {
                item.state = .on
            }
            submenu.addItem(item)
        }
        quality.submenu = submenu
        menu.addItem(quality)
    }

    private static func appendLatencyProbeItem(
        _ menu: NSMenu,
        model: StatusMenuModel,
        actions: StatusMenuActions
    ) {
        guard let toggle = actions.toggleLatencyProbe else { return }
        menu.addItem(NSMenuItem.separator())
        let title = model.latencyProbeEnabled
            ? "Latency Probe: On"
            : "Latency Probe: Off"
        menu.addItem(NSMenuItem(title: title, action: toggle, keyEquivalent: ""))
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

    private static func appendDevices(
        _ menu: NSMenu,
        rows: [DeviceRow],
        pairingWindowSeconds: UInt64,
        keychainNotice: String?,
        actions: StatusMenuActions
    ) {
        let header = NSMenuItem(title: "Devices", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if let keychainNotice {
            let notice = NSMenuItem(
                title: keychainNotice,
                action: nil,
                keyEquivalent: ""
            )
            notice.isEnabled = false
            menu.addItem(notice)
        }

        if rows.isEmpty {
            let empty = NSMenuItem(
                title: "No devices yet. Choose Pair New Device…",
                action: nil,
                keyEquivalent: ""
            )
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for row in rows {
                let item = NSMenuItem(
                    title: "\(bullet(for: row)) \(row.name)    \(row.subtitle)",
                    action: nil,
                    keyEquivalent: ""
                )
                item.submenu = deviceSubmenu(row: row, actions: actions)
                menu.addItem(item)
            }
        }

        let pairItem = NSMenuItem(
            title: PairingMenuTitles.pairNewDevice(
                remainingSeconds: pairingWindowSeconds
            ),
            action: actions.pairNewDevice,
            keyEquivalent: ""
        )
        pairItem.tag = StatusMenuItemTag.pairNewDevice
        menu.addItem(pairItem)
    }

    private static func bullet(for row: DeviceRow) -> String {
        switch row.status {
        case .connected: return "●"
        case .trusted: return "○"
        case .pendingApproval: return "◌"
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func deviceSubmenu(
        row: DeviceRow,
        actions: StatusMenuActions
    ) -> NSMenu {
        let submenu = NSMenu()
        for action in row.actions {
            let title: String
            switch action {
            case .setViewOnly: title = "View only"
            case .setControl: title = "Allow control"
            case .setMirror: title = "Mirror"
            case .setExtend: title = "Extend"
            case .setClipboardMode(let mode):
                title = "Clipboard: \(mode.label)"
            case .setNotificationsOn:
                title = "Show notifications from this device"
            case .setNotificationsOff:
                title = "Hide notifications from this device"
            case .setNotificationPreview(let mode):
                switch mode {
                case .always: title = "Preview: Always"
                case .hideContent: title = "Preview: Hide content"
                case .appNameOnly: title = "Preview: App name only"
                }
            case .showMutedApps: title = "Muted apps…"
            case .setFilesOn: title = "Files: On"
            case .setFilesOff: title = "Files: Off"
            case .disconnect: title = "Disconnect"
            case .forget: title = "Forget Device…"
            case .enterCode: title = "Enter Code…"
            case .reject: title = "Reject"
            }
            let item = NSMenuItem(
                title: title,
                action: actions.deviceAction,
                keyEquivalent: ""
            )
            item.representedObject = DeviceMenuCommand(
                deviceId: row.deviceId,
                action: action
            )
            if (action == .setViewOnly && row.permission == .viewOnly)
                || (action == .setControl && row.permission == .control)
                || (action == .setMirror && row.displayMode == .mirror)
                || (action == .setExtend && row.displayMode == .extend) {
                item.state = .on
            }
            submenu.addItem(item)
        }
        return submenu
    }
}

struct DeviceMenuCommand {
    var deviceId: Data
    var action: DeviceRowAction
}
