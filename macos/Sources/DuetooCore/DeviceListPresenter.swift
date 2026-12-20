import Foundation

public enum DeviceRowStatus: Equatable, Sendable {
    case connected
    case pendingApproval
    case trusted

    public var label: String {
        switch self {
        case .connected: return "Connected"
        case .pendingApproval: return "Pending approval"
        case .trusted: return "Trusted"
        }
    }
}

public enum DeviceRowAction: Equatable, Sendable {
    case setViewOnly
    case setControl
    case setMirror
    case setExtend
    case setClipboardMode(ClipboardMode)
    case setNotificationsOn
    case setNotificationsOff
    case setNotificationPreview(NotificationPreviewMode)
    case showMutedApps
    /// Spec 021 — per-device Files On (ask each batch).
    case setFilesOn
    /// Spec 021 — per-device Files Off (refuse offers / hide drop tile).
    case setFilesOff
    case disconnect
    case forget
    case enterCode
    case reject
}

public struct DeviceRow: Equatable, Sendable {
    public var deviceId: Data
    public var name: String
    public var address: String?
    public var transport: DeviceTransport?
    public var status: DeviceRowStatus
    public var permission: DevicePermission
    public var displayMode: DisplayMode
    /// Spec 021 — per-device Files On/Off (default On).
    public var filesEnabled: Bool
    public var actions: [DeviceRowAction]

    public init(
        deviceId: Data,
        name: String,
        address: String?,
        transport: DeviceTransport?,
        status: DeviceRowStatus,
        permission: DevicePermission,
        displayMode: DisplayMode = .mirror,
        filesEnabled: Bool = true,
        actions: [DeviceRowAction]
    ) {
        self.deviceId = deviceId
        self.name = name
        self.address = address
        self.transport = transport
        self.status = status
        self.permission = permission
        self.displayMode = displayMode
        self.filesEnabled = filesEnabled
        self.actions = actions
    }

    public var subtitle: String {
        switch status {
        case .connected:
            return "Connected · \(permissionLabel) · \(displayMode.label)"
        case .pendingApproval:
            return "Pending approval…"
        case .trusted:
            return "Trusted · Offline · \(permissionLabel) · \(displayMode.label)"
        }
    }

    private var permissionLabel: String {
        permission == .control ? "Control" : "View only"
    }
}

public struct ConnectedDeviceSnapshot: Equatable, Sendable {
    public var deviceId: Data
    public var name: String
    public var address: String
    public var transport: DeviceTransport
    public var permission: DevicePermission
    public var isPending: Bool
    public var displayMode: DisplayMode

    public init(
        deviceId: Data,
        name: String,
        address: String,
        transport: DeviceTransport,
        permission: DevicePermission,
        isPending: Bool,
        displayMode: DisplayMode = .mirror
    ) {
        self.deviceId = deviceId
        self.name = name
        self.address = address
        self.transport = transport
        self.permission = permission
        self.isPending = isPending
        self.displayMode = displayMode
    }
}

public enum DeviceListPresenter {
    public static func rows(
        connected: [ConnectedDeviceSnapshot],
        trusted: [TrustRecord],
        extendCapReached: Bool = false,
        filesEnabled: (Data) -> Bool = { _ in true }
    ) -> [DeviceRow] {
        var rows: [DeviceRow] = []
        var connectedIds = Set<Data>()
        for device in connected {
            connectedIds.insert(device.deviceId)
            rows.append(row(
                for: device,
                extendCapReached: extendCapReached,
                filesEnabled: filesEnabled(device.deviceId)
            ))
        }
        for record in trusted where !connectedIds.contains(record.deviceId) {
            let filesOn = filesEnabled(record.deviceId)
            rows.append(DeviceRow(
                deviceId: record.deviceId,
                name: record.name,
                address: nil,
                transport: nil,
                status: .trusted,
                permission: record.permission,
                displayMode: record.displayMode,
                filesEnabled: filesOn,
                actions: trustedActions(
                    permission: record.permission,
                    mode: record.displayMode,
                    extendCapReached: extendCapReached,
                    filesEnabled: filesOn
                )
            ))
        }
        return rows.sorted(by: sort)
    }

    private static func row(
        for device: ConnectedDeviceSnapshot,
        extendCapReached: Bool,
        filesEnabled: Bool
    ) -> DeviceRow {
        if device.isPending {
            return DeviceRow(
                deviceId: device.deviceId,
                name: device.name,
                address: device.address,
                transport: device.transport,
                status: .pendingApproval,
                permission: device.permission,
                displayMode: device.displayMode,
                filesEnabled: filesEnabled,
                actions: [.enterCode, .reject]
            )
        }
        return DeviceRow(
            deviceId: device.deviceId,
            name: device.name,
            address: device.address,
            transport: device.transport,
            status: .connected,
            permission: device.permission,
            displayMode: device.displayMode,
            filesEnabled: filesEnabled,
            actions: connectedActions(
                permission: device.permission,
                mode: device.displayMode,
                extendCapReached: extendCapReached,
                filesEnabled: filesEnabled
            )
        )
    }

    private static func connectedActions(
        permission: DevicePermission,
        mode: DisplayMode,
        extendCapReached: Bool,
        filesEnabled: Bool = true
    ) -> [DeviceRowAction] {
        var actions: [DeviceRowAction] = [
            permission == .control ? .setViewOnly : .setControl
        ]
        actions.append(contentsOf: modeActions(
            mode: mode,
            extendCapReached: extendCapReached
        ))
        actions.append(contentsOf: clipboardActions())
        actions.append(contentsOf: notificationActions())
        actions.append(filesEnabled ? .setFilesOff : .setFilesOn)
        actions.append(contentsOf: [.disconnect, .forget])
        return actions
    }

    private static func trustedActions(
        permission: DevicePermission,
        mode: DisplayMode,
        extendCapReached: Bool,
        filesEnabled: Bool = true
    ) -> [DeviceRowAction] {
        var actions: [DeviceRowAction] = [
            permission == .control ? .setViewOnly : .setControl
        ]
        actions.append(contentsOf: modeActions(
            mode: mode,
            extendCapReached: extendCapReached
        ))
        actions.append(contentsOf: clipboardActions())
        actions.append(contentsOf: notificationActions())
        actions.append(filesEnabled ? .setFilesOff : .setFilesOn)
        actions.append(.forget)
        return actions
    }

    private static func clipboardActions() -> [DeviceRowAction] {
        ClipboardMode.allCases.map { .setClipboardMode($0) }
    }

    /// Notification menu actions for trusted/connected devices (not pending).
    private static func notificationActions() -> [DeviceRowAction] {
        [
            .setNotificationsOn,
            .setNotificationsOff,
            .setNotificationPreview(.always),
            .setNotificationPreview(.hideContent),
            .setNotificationPreview(.appNameOnly),
            .showMutedApps
        ]
    }

    private static func modeActions(
        mode: DisplayMode,
        extendCapReached: Bool
    ) -> [DeviceRowAction] {
        switch mode {
        case .mirror:
            return extendCapReached ? [] : [.setExtend]
        case .extend:
            return [.setMirror]
        }
    }

    private static func sort(_ lhs: DeviceRow, _ rhs: DeviceRow) -> Bool {
        let rank: (DeviceRowStatus) -> Int = { status in
            switch status {
            case .pendingApproval: return 0
            case .connected: return 1
            case .trusted: return 2
            }
        }
        let ra = rank(lhs.status)
        let rb = rank(rhs.status)
        if ra != rb { return ra < rb }
        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}
