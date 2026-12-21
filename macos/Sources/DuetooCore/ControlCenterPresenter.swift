import Foundation

public enum ControlCenterTab: String, CaseIterable, Equatable, Sendable, Identifiable {
    case displays
    case devices
    case fileDrop
    case clipboard
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .displays: return "Displays"
        case .devices: return "Devices"
        case .fileDrop: return "File Drop"
        case .clipboard: return "Clipboard"
        case .settings: return "Settings"
        }
    }

    public var systemImage: String {
        switch self {
        case .displays: return "display"
        case .devices: return "laptopcomputer.and.ipad"
        case .fileDrop: return "doc.on.doc"
        case .clipboard: return "clipboard"
        case .settings: return "gearshape"
        }
    }
}

public struct DisplaySpec: Equatable, Sendable {
    public var widthPx: Int
    public var heightPx: Int
    public var refreshHz: Int

    public init(widthPx: Int, heightPx: Int, refreshHz: Int) {
        self.widthPx = widthPx
        self.heightPx = heightPx
        self.refreshHz = refreshHz
    }

    public var formattedPill: String {
        "\(widthPx) × \(heightPx) · \(refreshHz)Hz"
    }
}

public struct PhysicalExternalDisplay: Equatable, Sendable, Identifiable {
    public var id: UInt32
    public var name: String
    public var resolution: DisplaySpec
    public var isBuiltIn: Bool

    public init(
        id: UInt32,
        name: String,
        resolution: DisplaySpec,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.resolution = resolution
        self.isBuiltIn = isBuiltIn
    }
}

public struct ControlCenterInput: Equatable, Sendable {
    public var hostName: String
    public var hostResolution: DisplaySpec
    public var externalDisplays: [PhysicalExternalDisplay]
    public var deviceRows: [DeviceRow]
    public var selectedDeviceId: Data?
    public var activeDisplaySpecs: [Data: DisplaySpec]
    public var isStreaming: Bool
    public var streamingDeviceIds: Set<Data>
    public var qualityPreset: QualityPreset
    public var activeCodec: StreamCodec
    public var latencyProbeEnabled: Bool
    public var measuredLatencyMs: Int?
    public var clipboardModeByDevice: [Data: ClipboardMode]
    public var notificationsEnabledByDevice: [Data: Bool]
    public var incomingRequestsPaused: Bool

    public init(
        hostName: String,
        hostResolution: DisplaySpec,
        externalDisplays: [PhysicalExternalDisplay] = [],
        deviceRows: [DeviceRow],
        selectedDeviceId: Data?,
        activeDisplaySpecs: [Data: DisplaySpec],
        isStreaming: Bool,
        streamingDeviceIds: Set<Data> = [],
        qualityPreset: QualityPreset,
        activeCodec: StreamCodec,
        latencyProbeEnabled: Bool,
        measuredLatencyMs: Int?,
        clipboardModeByDevice: [Data: ClipboardMode],
        notificationsEnabledByDevice: [Data: Bool],
        incomingRequestsPaused: Bool
    ) {
        self.hostName = hostName
        self.hostResolution = hostResolution
        self.externalDisplays = externalDisplays
        self.deviceRows = deviceRows
        self.selectedDeviceId = selectedDeviceId
        self.activeDisplaySpecs = activeDisplaySpecs
        self.isStreaming = isStreaming
        self.streamingDeviceIds = streamingDeviceIds
        self.qualityPreset = qualityPreset
        self.activeCodec = activeCodec
        self.latencyProbeEnabled = latencyProbeEnabled
        self.measuredLatencyMs = measuredLatencyMs
        self.clipboardModeByDevice = clipboardModeByDevice
        self.notificationsEnabledByDevice = notificationsEnabledByDevice
        self.incomingRequestsPaused = incomingRequestsPaused
    }
}

public struct ControlCenterTelemetry: Equatable, Sendable {
    public var isConnected: Bool
    public var text: String

    public init(isConnected: Bool, text: String) {
        self.isConnected = isConnected
        self.text = text
    }
}

public struct ControlCenterHostDisplay: Equatable, Sendable {
    public var title: String
    public var badge: String
    public var specPill: String

    public init(title: String, badge: String, specPill: String) {
        self.title = title
        self.badge = badge
        self.specPill = specPill
    }
}

public struct ControlCenterExternalDisplay: Equatable, Sendable, Identifiable {
    public var id: UInt32
    public var displayIndex: Int
    public var name: String
    public var badge: String
    public var specPill: String

    public init(
        id: UInt32,
        displayIndex: Int,
        name: String,
        badge: String = "External",
        specPill: String
    ) {
        self.id = id
        self.displayIndex = displayIndex
        self.name = name
        self.badge = badge
        self.specPill = specPill
    }
}

public struct ControlCenterConnectedDisplay: Equatable, Sendable, Identifiable {
    public var id: Data { deviceId }
    public var deviceId: Data
    public var displayIndex: Int
    public var deviceName: String
    public var modeTitle: String
    public var modeBadge: String
    public var specPill: String
    public var isSelected: Bool
    public var isStreaming: Bool

    public init(
        deviceId: Data,
        displayIndex: Int = 2,
        deviceName: String,
        modeTitle: String,
        modeBadge: String,
        specPill: String,
        isSelected: Bool = false,
        isStreaming: Bool = false
    ) {
        self.deviceId = deviceId
        self.displayIndex = displayIndex
        self.deviceName = deviceName
        self.modeTitle = modeTitle
        self.modeBadge = modeBadge
        self.specPill = specPill
        self.isSelected = isSelected
        self.isStreaming = isStreaming
    }
}

public struct ControlCenterFooterStatus: Equatable, Sendable {
    public var isConnected: Bool
    public var title: String
    public var subtitle: String
    public var transport: DeviceTransport?

    public init(
        isConnected: Bool,
        title: String,
        subtitle: String,
        transport: DeviceTransport?
    ) {
        self.isConnected = isConnected
        self.title = title
        self.subtitle = subtitle
        self.transport = transport
    }
}

public struct ControlCenterViewState: Equatable, Sendable {
    public var headerSubtitle: String
    public var telemetry: ControlCenterTelemetry
    public var hostDisplay: ControlCenterHostDisplay
    public var externalDisplays: [ControlCenterExternalDisplay]
    public var connectedDisplay: ControlCenterConnectedDisplay?
    public var connectedDisplays: [ControlCenterConnectedDisplay]
    public var activeDeviceId: Data?
    public var isActiveDeviceStreaming: Bool
    public var displayMode: DisplayMode
    public var sharpnessHevcEnabled: Bool
    public var sharpnessSubtitle: String
    public var sharedClipboardEnabled: Bool
    public var fileDropEnabled: Bool
    public var androidNotificationsEnabled: Bool
    public var zeroTapAutoConnectEnabled: Bool
    public var footerStatus: ControlCenterFooterStatus

    public init(
        headerSubtitle: String,
        telemetry: ControlCenterTelemetry,
        hostDisplay: ControlCenterHostDisplay,
        externalDisplays: [ControlCenterExternalDisplay] = [],
        connectedDisplay: ControlCenterConnectedDisplay?,
        connectedDisplays: [ControlCenterConnectedDisplay] = [],
        activeDeviceId: Data?,
        isActiveDeviceStreaming: Bool = false,
        displayMode: DisplayMode,
        sharpnessHevcEnabled: Bool,
        sharpnessSubtitle: String,
        sharedClipboardEnabled: Bool,
        fileDropEnabled: Bool,
        androidNotificationsEnabled: Bool,
        zeroTapAutoConnectEnabled: Bool,
        footerStatus: ControlCenterFooterStatus
    ) {
        self.headerSubtitle = headerSubtitle
        self.telemetry = telemetry
        self.hostDisplay = hostDisplay
        self.externalDisplays = externalDisplays
        self.connectedDisplay = connectedDisplay
        self.connectedDisplays = connectedDisplays
        self.activeDeviceId = activeDeviceId
        self.isActiveDeviceStreaming = isActiveDeviceStreaming
        self.displayMode = displayMode
        self.sharpnessHevcEnabled = sharpnessHevcEnabled
        self.sharpnessSubtitle = sharpnessSubtitle
        self.sharedClipboardEnabled = sharedClipboardEnabled
        self.fileDropEnabled = fileDropEnabled
        self.androidNotificationsEnabled = androidNotificationsEnabled
        self.zeroTapAutoConnectEnabled = zeroTapAutoConnectEnabled
        self.footerStatus = footerStatus
    }
}

public enum ControlCenterPresenter {
    public static func present(_ input: ControlCenterInput) -> ControlCenterViewState {
        let connectedRows = input.deviceRows.filter { $0.status == .connected }
        let activeRow = resolveActiveDevice(
            connectedRows: connectedRows,
            selectedDeviceId: input.selectedDeviceId
        )
        let hostDisplay = ControlCenterHostDisplay(
            title: "Built-in Display",
            badge: "Primary",
            specPill: input.hostResolution.formattedPill
        )
        let externalDisplays = input.externalDisplays.enumerated().map { index, display in
            ControlCenterExternalDisplay(
                id: display.id,
                displayIndex: index + 2,
                name: display.name,
                badge: "External",
                specPill: display.resolution.formattedPill
            )
        }

        guard let device = activeRow else {
            return disconnectedState(
                input: input,
                hostDisplay: hostDisplay,
                externalDisplays: externalDisplays
            )
        }
        return connectedState(
            device: device,
            connectedRows: connectedRows,
            input: input,
            hostDisplay: hostDisplay,
            externalDisplays: externalDisplays
        )
    }

    private static func sharpnessSummary(
        for input: ControlCenterInput
    ) -> (enabled: Bool, subtitle: String) {
        let enabled = input.qualityPreset == .sharp || input.activeCodec == .hevc
        let subtitle = "Adaptive Bitrate · HiDPI · \(input.qualityPreset.fps) FPS"
        return (enabled, subtitle)
    }

    private static func disconnectedState(
        input: ControlCenterInput,
        hostDisplay: ControlCenterHostDisplay,
        externalDisplays: [ControlCenterExternalDisplay]
    ) -> ControlCenterViewState {
        let sharpness = sharpnessSummary(for: input)
        return ControlCenterViewState(
            headerSubtitle: "Host: \(input.hostName) → Waiting for device",
            telemetry: ControlCenterTelemetry(
                isConnected: false,
                text: "Waiting for device"
            ),
            hostDisplay: hostDisplay,
            externalDisplays: externalDisplays,
            connectedDisplay: nil,
            connectedDisplays: [],
            activeDeviceId: nil,
            isActiveDeviceStreaming: false,
            displayMode: .extend,
            sharpnessHevcEnabled: sharpness.enabled,
            sharpnessSubtitle: sharpness.subtitle,
            sharedClipboardEnabled: false,
            fileDropEnabled: false,
            androidNotificationsEnabled: false,
            zeroTapAutoConnectEnabled: !input.incomingRequestsPaused,
            footerStatus: ControlCenterFooterStatus(
                isConnected: false,
                title: "No device connected",
                subtitle: "Ready to pair or connect",
                transport: nil
            )
        )
    }

    private static func connectedState(
        device: DeviceRow,
        connectedRows: [DeviceRow],
        input: ControlCenterInput,
        hostDisplay: ControlCenterHostDisplay,
        externalDisplays: [ControlCenterExternalDisplay]
    ) -> ControlCenterViewState {
        let sharpness = sharpnessSummary(for: input)
        let firstDuetooIndex = 2 + externalDisplays.count
        let connectedDisplays = connectedRows.enumerated().map { index, row in
            makeConnectedDisplay(
                row: row,
                displayIndex: firstDuetooIndex + index,
                isSelected: row.deviceId == device.deviceId,
                input: input
            )
        }
        let activeDisplay = connectedDisplays.first(where: { $0.deviceId == device.deviceId })
        let activeStreaming = activeDisplay?.isStreaming ?? false
        let transportLabel = shortTransportLabel(device.transport)
        let telemetryText = makeTelemetryText(
            transportLabel: transportLabel,
            isStreaming: activeStreaming,
            fps: input.qualityPreset.fps,
            latencyProbeEnabled: input.latencyProbeEnabled,
            measuredLatencyMs: input.measuredLatencyMs
        )
        let clipboardMode = input.clipboardModeByDevice[device.deviceId] ?? .off
        let notificationsOn = input.notificationsEnabledByDevice[device.deviceId] ?? false
        let headerSubtitle = makeHeaderSubtitle(
            hostName: input.hostName,
            connectedCount: connectedRows.count,
            activeDeviceName: device.name
        )

        return ControlCenterViewState(
            headerSubtitle: headerSubtitle,
            telemetry: ControlCenterTelemetry(isConnected: true, text: telemetryText),
            hostDisplay: hostDisplay,
            externalDisplays: externalDisplays,
            connectedDisplay: activeDisplay,
            connectedDisplays: connectedDisplays,
            activeDeviceId: device.deviceId,
            isActiveDeviceStreaming: activeStreaming,
            displayMode: device.displayMode,
            sharpnessHevcEnabled: sharpness.enabled,
            sharpnessSubtitle: sharpness.subtitle,
            sharedClipboardEnabled: clipboardMode != .off,
            fileDropEnabled: device.filesEnabled,
            androidNotificationsEnabled: notificationsOn,
            zeroTapAutoConnectEnabled: !input.incomingRequestsPaused,
            footerStatus: ControlCenterFooterStatus(
                isConnected: true,
                title: device.name,
                subtitle: "Connected via \(transportLabel)",
                transport: device.transport
            )
        )
    }

    private static func makeConnectedDisplay(
        row: DeviceRow,
        displayIndex: Int,
        isSelected: Bool,
        input: ControlCenterInput
    ) -> ControlCenterConnectedDisplay {
        ControlCenterConnectedDisplay(
            deviceId: row.deviceId,
            displayIndex: displayIndex,
            deviceName: row.name,
            modeTitle: row.displayMode == .extend ? "Extended Display" : "Mirrored Display",
            modeBadge: row.displayMode == .extend ? "Extend" : "Mirror",
            specPill: input.activeDisplaySpecs[row.deviceId]?.formattedPill ?? "Negotiating display…",
            isSelected: isSelected,
            isStreaming: isDeviceStreaming(row.deviceId, input: input)
        )
    }

    private static func makeHeaderSubtitle(
        hostName: String,
        connectedCount: Int,
        activeDeviceName: String
    ) -> String {
        if connectedCount > 1 {
            return "Host: \(hostName) → \(connectedCount) connected · Configuring: \(activeDeviceName)"
        }
        return "Host: \(hostName) → \(activeDeviceName)"
    }

    private static func isDeviceStreaming(
        _ deviceId: Data,
        input: ControlCenterInput
    ) -> Bool {
        if !input.streamingDeviceIds.isEmpty {
            return input.streamingDeviceIds.contains(deviceId)
        }
        return input.isStreaming
    }

    private static func resolveActiveDevice(
        connectedRows: [DeviceRow],
        selectedDeviceId: Data?
    ) -> DeviceRow? {
        if let selectedDeviceId,
           let matched = connectedRows.first(where: { $0.deviceId == selectedDeviceId }) {
            return matched
        }
        return connectedRows.first
    }

    public static func shortTransportLabel(_ transport: DeviceTransport?) -> String {
        switch transport {
        case .usbCable: return "USB-C"
        case .wifi: return "Wi-Fi"
        case .thisMac: return "This Mac"
        case nil: return "Wi-Fi"
        }
    }

    private static func makeTelemetryText(
        transportLabel: String,
        isStreaming: Bool,
        fps: Int,
        latencyProbeEnabled: Bool,
        measuredLatencyMs: Int?
    ) -> String {
        guard isStreaming else {
            return "Connected · \(transportLabel) · Ready"
        }
        if latencyProbeEnabled, let latencyMs = measuredLatencyMs {
            return "Connected · \(transportLabel) · \(fps)fps · \(latencyMs)ms"
        }
        return "Connected · \(transportLabel) · \(fps)fps · Low Latency"
    }
}
