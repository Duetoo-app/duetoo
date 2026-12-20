import XCTest
@testable import DuetooCore

final class ControlCenterPresenterTests: XCTestCase {
    func testDisconnectedSummaryAndTelemetry() {
        let input = ControlCenterInput(
            hostName: "MacBook Pro 16\"",
            hostResolution: DisplaySpec(widthPx: 3456, heightPx: 2234, refreshHz: 120),
            deviceRows: [],
            selectedDeviceId: nil,
            activeDisplaySpecs: [:],
            isStreaming: false,
            qualityPreset: .balanced,
            activeCodec: .avc,
            latencyProbeEnabled: false,
            measuredLatencyMs: nil,
            clipboardModeByDevice: [:],
            notificationsEnabledByDevice: [:],
            incomingRequestsPaused: false
        )

        let state = ControlCenterPresenter.present(input)
        XCTAssertEqual(state.headerSubtitle, "Host: MacBook Pro 16\" → Waiting for device")
        XCTAssertFalse(state.telemetry.isConnected)
        XCTAssertEqual(state.telemetry.text, "Waiting for device")
        XCTAssertEqual(state.hostDisplay.specPill, "3456 × 2234 · 120Hz")
        XCTAssertNil(state.connectedDisplay)
        XCTAssertEqual(state.footerStatus.title, "No device connected")
        XCTAssertEqual(state.footerStatus.subtitle, "Ready to pair or connect")
        XCTAssertFalse(state.footerStatus.isConnected)
        XCTAssertTrue(state.zeroTapAutoConnectEnabled)
    }

    func testConnectedUSBStreamingWithMeasuredLatency() {
        let devId = Data([0xAA, 0xBB])
        let row = DeviceRow(
            deviceId: devId,
            name: "Galaxy Tab S9 Ultra",
            address: "127.0.0.1",
            transport: .usbCable,
            status: .connected,
            permission: .control,
            displayMode: .extend,
            filesEnabled: true,
            actions: []
        )
        let input = ControlCenterInput(
            hostName: "MacBook Pro 16\"",
            hostResolution: DisplaySpec(widthPx: 3456, heightPx: 2234, refreshHz: 120),
            deviceRows: [row],
            selectedDeviceId: nil,
            activeDisplaySpecs: [
                devId: DisplaySpec(widthPx: 2960, heightPx: 1848, refreshHz: 60)
            ],
            isStreaming: true,
            qualityPreset: .sharp,
            activeCodec: .hevc,
            latencyProbeEnabled: true,
            measuredLatencyMs: 12,
            clipboardModeByDevice: [devId: .both],
            notificationsEnabledByDevice: [devId: true],
            incomingRequestsPaused: false
        )

        let state = ControlCenterPresenter.present(input)
        XCTAssertEqual(
            state.headerSubtitle,
            "Host: MacBook Pro 16\" → Galaxy Tab S9 Ultra"
        )
        XCTAssertTrue(state.telemetry.isConnected)
        XCTAssertEqual(state.telemetry.text, "Connected · USB-C · 60fps · 12ms")
        XCTAssertEqual(state.connectedDisplay?.deviceName, "Galaxy Tab S9 Ultra")
        XCTAssertEqual(state.connectedDisplay?.modeTitle, "Extended Display")
        XCTAssertEqual(state.connectedDisplay?.modeBadge, "Extend")
        XCTAssertEqual(state.connectedDisplay?.specPill, "2960 × 1848 · 60Hz")
        XCTAssertEqual(state.displayMode, .extend)
        XCTAssertTrue(state.sharpnessHevcEnabled)
        XCTAssertTrue(state.sharedClipboardEnabled)
        XCTAssertTrue(state.fileDropEnabled)
        XCTAssertTrue(state.androidNotificationsEnabled)
        XCTAssertTrue(state.zeroTapAutoConnectEnabled)
        XCTAssertEqual(state.footerStatus.title, "Galaxy Tab S9 Ultra")
        XCTAssertEqual(state.footerStatus.subtitle, "Connected via USB-C")
        XCTAssertTrue(state.footerStatus.isConnected)
        XCTAssertEqual(state.footerStatus.transport, .usbCable)
    }

    func testConnectedWiFiStreamingWithoutLatencyProbeShowsLowLatency() {
        let devId = Data([0x01])
        let row = DeviceRow(
            deviceId: devId,
            name: "MatePad Pro",
            address: "192.168.1.40",
            transport: .wifi,
            status: .connected,
            permission: .viewOnly,
            displayMode: .mirror,
            filesEnabled: false,
            actions: []
        )
        let input = ControlCenterInput(
            hostName: "MacBook Air",
            hostResolution: DisplaySpec(widthPx: 2560, heightPx: 1664, refreshHz: 60),
            deviceRows: [row],
            selectedDeviceId: devId,
            activeDisplaySpecs: [
                devId: DisplaySpec(widthPx: 2800, heightPx: 1840, refreshHz: 60)
            ],
            isStreaming: true,
            qualityPreset: .energy,
            activeCodec: .avc,
            latencyProbeEnabled: false,
            measuredLatencyMs: nil,
            clipboardModeByDevice: [devId: .off],
            notificationsEnabledByDevice: [devId: false],
            incomingRequestsPaused: true
        )

        let state = ControlCenterPresenter.present(input)
        XCTAssertEqual(state.telemetry.text, "Connected · Wi-Fi · 30fps · Low Latency")
        XCTAssertEqual(state.connectedDisplay?.modeTitle, "Mirrored Display")
        XCTAssertEqual(state.connectedDisplay?.modeBadge, "Mirror")
        XCTAssertEqual(state.displayMode, .mirror)
        XCTAssertFalse(state.sharpnessHevcEnabled)
        XCTAssertFalse(state.sharedClipboardEnabled)
        XCTAssertFalse(state.fileDropEnabled)
        XCTAssertFalse(state.androidNotificationsEnabled)
        XCTAssertFalse(state.zeroTapAutoConnectEnabled)
        XCTAssertEqual(state.footerStatus.subtitle, "Connected via Wi-Fi")
    }

    func testConnectedButIdleStreamingShowsReadyTelemetry() {
        let devId = Data([0x02])
        let row = DeviceRow(
            deviceId: devId,
            name: "Pixel Tablet",
            address: "192.168.1.55",
            transport: .wifi,
            status: .connected,
            permission: .viewOnly,
            displayMode: .extend,
            filesEnabled: true,
            actions: []
        )
        let input = ControlCenterInput(
            hostName: "Mac mini",
            hostResolution: DisplaySpec(widthPx: 3840, heightPx: 2160, refreshHz: 60),
            deviceRows: [row],
            selectedDeviceId: nil,
            activeDisplaySpecs: [:],
            isStreaming: false,
            qualityPreset: .balanced,
            activeCodec: .avc,
            latencyProbeEnabled: false,
            measuredLatencyMs: nil,
            clipboardModeByDevice: [:],
            notificationsEnabledByDevice: [:],
            incomingRequestsPaused: false
        )

        let state = ControlCenterPresenter.present(input)
        XCTAssertTrue(state.telemetry.isConnected)
        XCTAssertEqual(state.telemetry.text, "Connected · Wi-Fi · Ready")
        XCTAssertEqual(state.connectedDisplay?.specPill, "Negotiating display…")
    }

    func testExplicitSelectedDeviceOverridesFirstConnected() {
        let devA = Data([0x0A])
        let devB = Data([0x0B])
        let rows = [
            DeviceRow(
                deviceId: devA,
                name: "Tablet A",
                address: "127.0.0.1",
                transport: .usbCable,
                status: .connected,
                permission: .control,
                displayMode: .extend,
                filesEnabled: true,
                actions: []
            ),
            DeviceRow(
                deviceId: devB,
                name: "Phone B",
                address: "192.168.1.99",
                transport: .wifi,
                status: .connected,
                permission: .viewOnly,
                displayMode: .mirror,
                filesEnabled: false,
                actions: []
            )
        ]
        let input = ControlCenterInput(
            hostName: "MacBook Pro",
            hostResolution: DisplaySpec(widthPx: 3024, heightPx: 1964, refreshHz: 120),
            deviceRows: rows,
            selectedDeviceId: devB,
            activeDisplaySpecs: [:],
            isStreaming: true,
            qualityPreset: .balanced,
            activeCodec: .hevc,
            latencyProbeEnabled: false,
            measuredLatencyMs: nil,
            clipboardModeByDevice: [devA: .both, devB: .macToDevice],
            notificationsEnabledByDevice: [devA: false, devB: true],
            incomingRequestsPaused: false
        )

        let state = ControlCenterPresenter.present(input)
        XCTAssertEqual(state.activeDeviceId, devB)
        XCTAssertEqual(state.connectedDisplay?.deviceName, "Phone B")
        XCTAssertEqual(state.displayMode, .mirror)
        XCTAssertTrue(state.sharedClipboardEnabled)
        XCTAssertFalse(state.fileDropEnabled)
        XCTAssertTrue(state.androidNotificationsEnabled)
    }

    func testNavigationSectionsOrderAndTitles() {
        XCTAssertEqual(
            ControlCenterTab.allCases.map(\.title),
            ["Displays", "Devices", "File Drop", "Clipboard", "Settings"]
        )
    }
}
