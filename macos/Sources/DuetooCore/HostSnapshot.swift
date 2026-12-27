import Foundation

/// Per-session live snapshot captured on `NetworkServer`'s serial queue.
public struct HostSnapshotSessionInput: Equatable, Sendable {
    public var deviceId: Data
    public var deviceName: String
    public var remoteAddress: String
    public var transport: DeviceTransport
    public var permission: DevicePermission
    public var isPendingApproval: Bool
    public var isReady: Bool
    public var displayMode: DisplayMode
    public var fileTransferNegotiated: Bool
    public var hello: HelloMessage?
    public var latencyMs: Int?
    public var transferSnapshots: [TransferSnapshot]

    public init(
        deviceId: Data,
        deviceName: String,
        remoteAddress: String,
        transport: DeviceTransport,
        permission: DevicePermission,
        isPendingApproval: Bool,
        isReady: Bool,
        displayMode: DisplayMode = .mirror,
        fileTransferNegotiated: Bool = false,
        hello: HelloMessage? = nil,
        latencyMs: Int? = nil,
        transferSnapshots: [TransferSnapshot] = []
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.remoteAddress = remoteAddress
        self.transport = transport
        self.permission = permission
        self.isPendingApproval = isPendingApproval
        self.isReady = isReady
        self.displayMode = displayMode
        self.fileTransferNegotiated = fileTransferNegotiated
        self.hello = hello
        self.latencyMs = latencyMs
        self.transferSnapshots = transferSnapshots
    }
}

/// Immutable host state snapshot produced in one batched read off the main thread.
public struct HostSnapshot: Equatable, Sendable {
    public static let empty = HostSnapshot()

    public var deviceRows: [DeviceRow]
    public var isClipboardPaused: Bool
    public var pairingWindowRemaining: UInt64
    public var fileDropTargets: [FileDropTargetRow]
    public var transferSnapshots: [TransferSnapshot]
    public var clipboardModes: [Data: ClipboardMode]
    public var notificationsEnabled: [Data: Bool]
    public var notificationPreviews: [Data: NotificationPreviewMode]
    public var telemetryByDevice: [Data: DeviceTelemetry]
    public var latencyMsByDevice: [Data: Int]
    public var helloByDevice: [Data: HelloMessage]

    public init(
        deviceRows: [DeviceRow] = [],
        isClipboardPaused: Bool = false,
        pairingWindowRemaining: UInt64 = 0,
        fileDropTargets: [FileDropTargetRow] = [],
        transferSnapshots: [TransferSnapshot] = [],
        clipboardModes: [Data: ClipboardMode] = [:],
        notificationsEnabled: [Data: Bool] = [:],
        notificationPreviews: [Data: NotificationPreviewMode] = [:],
        telemetryByDevice: [Data: DeviceTelemetry] = [:],
        latencyMsByDevice: [Data: Int] = [:],
        helloByDevice: [Data: HelloMessage] = [:]
    ) {
        self.deviceRows = deviceRows
        self.isClipboardPaused = isClipboardPaused
        self.pairingWindowRemaining = pairingWindowRemaining
        self.fileDropTargets = fileDropTargets
        self.transferSnapshots = transferSnapshots
        self.clipboardModes = clipboardModes
        self.notificationsEnabled = notificationsEnabled
        self.notificationPreviews = notificationPreviews
        self.telemetryByDevice = telemetryByDevice
        self.latencyMsByDevice = latencyMsByDevice
        self.helloByDevice = helloByDevice
    }

    private struct CollectedSessions {
        var connected: [ConnectedDeviceSnapshot] = []
        var fileDropInputs: [FileDropDeviceInput] = []
        var transfers: [TransferSnapshot] = []
        var latencyByDevice: [Data: Int] = [:]
        var helloByDevice: [Data: HelloMessage] = [:]
    }

    // swiftlint:disable:next function_parameter_count
    public static func build(
        sessions: [HostSnapshotSessionInput],
        trusted: [TrustRecord],
        extendCapReached: Bool,
        isClipboardPaused: Bool,
        pairingWindowRemaining: UInt64,
        telemetryByDevice: [Data: DeviceTelemetry],
        filesEnabled: (Data) -> Bool,
        clipboardMode: (Data, TrustRecord?) -> ClipboardMode,
        notificationsEnabled: (Data, TrustRecord?) -> Bool,
        notificationPreview: (Data) -> NotificationPreviewMode
    ) -> HostSnapshot {
        let collected = collectSessions(sessions, filesEnabled: filesEnabled)
        let rows = DeviceListPresenter.rows(
            connected: collected.connected,
            trusted: trusted,
            extendCapReached: extendCapReached,
            filesEnabled: filesEnabled
        )
        let trustedById = Dictionary(
            trusted.map { ($0.deviceId, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var clipMap: [Data: ClipboardMode] = [:]
        var notifMap: [Data: Bool] = [:]
        var previewMap: [Data: NotificationPreviewMode] = [:]
        var telemetryMap: [Data: DeviceTelemetry] = [:]
        for row in rows {
            let record = trustedById[row.deviceId]
            clipMap[row.deviceId] = clipboardMode(row.deviceId, record)
            notifMap[row.deviceId] = notificationsEnabled(row.deviceId, record)
            previewMap[row.deviceId] = notificationPreview(row.deviceId)
            if let telemetry = telemetryByDevice[row.deviceId] {
                telemetryMap[row.deviceId] = telemetry
            }
        }

        return HostSnapshot(
            deviceRows: rows,
            isClipboardPaused: isClipboardPaused,
            pairingWindowRemaining: pairingWindowRemaining,
            fileDropTargets: FileDropTargetsPresenter.rows(devices: collected.fileDropInputs),
            transferSnapshots: collected.transfers,
            clipboardModes: clipMap,
            notificationsEnabled: notifMap,
            notificationPreviews: previewMap,
            telemetryByDevice: telemetryMap,
            latencyMsByDevice: collected.latencyByDevice,
            helloByDevice: collected.helloByDevice
        )
    }

    private static func collectSessions(
        _ sessions: [HostSnapshotSessionInput],
        filesEnabled: (Data) -> Bool
    ) -> CollectedSessions {
        var out = CollectedSessions()
        for session in sessions {
            if session.isPendingApproval || session.isReady {
                out.connected.append(
                    ConnectedDeviceSnapshot(
                        deviceId: session.deviceId,
                        name: session.deviceName,
                        address: session.remoteAddress,
                        transport: session.transport,
                        permission: session.permission,
                        isPending: session.isPendingApproval,
                        displayMode: session.displayMode
                    )
                )
            }
            if session.isReady && !session.isPendingApproval {
                out.fileDropInputs.append(
                    FileDropDeviceInput(
                        id: session.deviceId,
                        name: session.deviceName,
                        hasCapability: session.fileTransferNegotiated,
                        filesEnabled: filesEnabled(session.deviceId)
                    )
                )
            }
            if !session.transferSnapshots.isEmpty {
                out.transfers.append(contentsOf: session.transferSnapshots)
            }
            if let rtt = session.latencyMs, out.latencyByDevice[session.deviceId] == nil {
                out.latencyByDevice[session.deviceId] = rtt
            }
            if let hello = session.hello, out.helloByDevice[session.deviceId] == nil {
                out.helloByDevice[session.deviceId] = hello
            }
        }
        return out
    }
}
