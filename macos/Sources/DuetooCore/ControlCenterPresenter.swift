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

public struct ControlCenterInput: Equatable, Sendable {
    public var hostName: String
    public var hostResolution: DisplaySpec
    public var deviceRows: [DeviceRow]
    public var selectedDeviceId: Data?
    public var activeDisplaySpecs: [Data: DisplaySpec]
    public var isStreaming: Bool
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
        deviceRows: [DeviceRow],
        selectedDeviceId: Data?,
        activeDisplaySpecs: [Data: DisplaySpec],
        isStreaming: Bool,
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
        self.deviceRows = deviceRows
        self.selectedDeviceId = selectedDeviceId
        self.activeDisplaySpecs = activeDisplaySpecs
        self.isStreaming = isStreaming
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

public struct ControlCenterConnectedDisplay: Equatable, Sendable {
    public var deviceId: Data
    public var deviceName: String
    public var modeTitle: String
    public var modeBadge: String
    public var specPill: String

    public init(
        deviceId: Data,
        deviceName: String,
        modeTitle: String,
        modeBadge: String,
        specPill: String
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.modeTitle = modeTitle
        self.modeBadge = modeBadge
        self.specPill = specPill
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
    public var connectedDisplay: ControlCenterConnectedDisplay?
    public var activeDeviceId: Data?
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
        connectedDisplay: ControlCenterConnectedDisplay?,
        activeDeviceId: Data?,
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
        self.connectedDisplay = connectedDisplay
        self.activeDeviceId = activeDeviceId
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
        let sharpnessEnabled = input.qualityPreset == .sharp || input.activeCodec == .hevc
        let sharpnessSubtitle = "Adaptive Bitrate · HiDPI · \(input.qualityPreset.fps) FPS"

        guard let device = activeRow else {
            return disconnectedState(
                input: input,
                hostDisplay: hostDisplay,
                sharpnessEnabled: sharpnessEnabled,
                sharpnessSubtitle: sharpnessSubtitle
            )
        }
        return connectedState(
            device: device,
            input: input,
            hostDisplay: hostDisplay,
            sharpnessEnabled: sharpnessEnabled,
            sharpnessSubtitle: sharpnessSubtitle
        )
    }

    private static func disconnectedState(
        input: ControlCenterInput,
        hostDisplay: ControlCenterHostDisplay,
        sharpnessEnabled: Bool,
        sharpnessSubtitle: String
    ) -> ControlCenterViewState {
        ControlCenterViewState(
            headerSubtitle: "Host: \(input.hostName) → Waiting for device",
            telemetry: ControlCenterTelemetry(
                isConnected: false,
                text: "Waiting for device"
            ),
            hostDisplay: hostDisplay,
            connectedDisplay: nil,
            activeDeviceId: nil,
            displayMode: .extend,
            sharpnessHevcEnabled: sharpnessEnabled,
            sharpnessSubtitle: sharpnessSubtitle,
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
        input: ControlCenterInput,
        hostDisplay: ControlCenterHostDisplay,
        sharpnessEnabled: Bool,
        sharpnessSubtitle: String
    ) -> ControlCenterViewState {
        let transportLabel = shortTransportLabel(device.transport)
        let telemetryText = makeTelemetryText(
            transportLabel: transportLabel,
            isStreaming: input.isStreaming,
            fps: input.qualityPreset.fps,
            latencyProbeEnabled: input.latencyProbeEnabled,
            measuredLatencyMs: input.measuredLatencyMs
        )
        let connectedDisplay = ControlCenterConnectedDisplay(
            deviceId: device.deviceId,
            deviceName: device.name,
            modeTitle: device.displayMode == .extend ? "Extended Display" : "Mirrored Display",
            modeBadge: device.displayMode == .extend ? "Extend" : "Mirror",
            specPill: input.activeDisplaySpecs[device.deviceId]?.formattedPill ?? "Negotiating display…"
        )
        let clipboardMode = input.clipboardModeByDevice[device.deviceId] ?? .off
        let notificationsOn = input.notificationsEnabledByDevice[device.deviceId] ?? false

        return ControlCenterViewState(
            headerSubtitle: "Host: \(input.hostName) → \(device.name)",
            telemetry: ControlCenterTelemetry(isConnected: true, text: telemetryText),
            hostDisplay: hostDisplay,
            connectedDisplay: connectedDisplay,
            activeDeviceId: device.deviceId,
            displayMode: device.displayMode,
            sharpnessHevcEnabled: sharpnessEnabled,
            sharpnessSubtitle: sharpnessSubtitle,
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
