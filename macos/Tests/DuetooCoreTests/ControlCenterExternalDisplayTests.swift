import XCTest
@testable import DuetooCore

final class ControlCenterExternalDisplayTests: XCTestCase {
    func testExternalMonitorWithNoDuetooDevicesConnected() {
        let hdmi = PhysicalExternalDisplay(
            id: 42,
            name: "LG UltraGear",
            resolution: DisplaySpec(widthPx: 2560, heightPx: 1440, refreshHz: 144)
        )
        let input = ControlCenterInput(
            hostName: "MacBook Pro 16\"",
            hostResolution: DisplaySpec(widthPx: 3456, heightPx: 2234, refreshHz: 120),
            externalDisplays: [hdmi],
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
        XCTAssertEqual(state.externalDisplays.count, 1)
        XCTAssertEqual(state.externalDisplays[0].id, 42)
        XCTAssertEqual(state.externalDisplays[0].displayIndex, 2)
        XCTAssertEqual(state.externalDisplays[0].name, "LG UltraGear")
        XCTAssertEqual(state.externalDisplays[0].badge, "External")
        XCTAssertEqual(state.externalDisplays[0].specPill, "2560 × 1440 · 144Hz")
        XCTAssertTrue(state.connectedDisplays.isEmpty)
        XCTAssertNil(state.activeDeviceId)
        XCTAssertFalse(state.telemetry.isConnected)
    }

    func testExternalMonitorWithConnectedDuetooDevicesOffsetsIndices() {
        let hdmi = PhysicalExternalDisplay(
            id: 42,
            name: "Dell U2723QE",
            resolution: DisplaySpec(widthPx: 3840, heightPx: 2160, refreshHz: 60)
        )
        let devA = Data([0xAA])
        let devB = Data([0xBB])
        let rows = [
            makeConnectedRow(id: devA, name: "MatePad Pro", transport: .usbCable, mode: .extend),
            makeConnectedRow(id: devB, name: "RMX3840", transport: .wifi, mode: .mirror)
        ]
        let input = ControlCenterInput(
            hostName: "MacBook Pro 16\"",
            hostResolution: DisplaySpec(widthPx: 3456, heightPx: 2234, refreshHz: 120),
            externalDisplays: [hdmi],
            deviceRows: rows,
            selectedDeviceId: devB,
            activeDisplaySpecs: [:],
            isStreaming: true,
            streamingDeviceIds: [devA],
            qualityPreset: .sharp,
            activeCodec: .hevc,
            latencyProbeEnabled: false,
            measuredLatencyMs: nil,
            clipboardModeByDevice: [:],
            notificationsEnabledByDevice: [:],
            incomingRequestsPaused: false
        )

        let state = ControlCenterPresenter.present(input)
        XCTAssertEqual(state.externalDisplays.map(\.displayIndex), [2])
        XCTAssertEqual(state.externalDisplays[0].specPill, "3840 × 2160 · 60Hz")
        XCTAssertEqual(state.connectedDisplays.map(\.displayIndex), [3, 4])
        XCTAssertEqual(state.activeDeviceId, devB)
        XCTAssertTrue(state.connectedDisplays[1].isSelected)
        XCTAssertFalse(state.connectedDisplays[0].isSelected)
    }

    private func makeConnectedRow(
        id: Data,
        name: String,
        transport: DeviceTransport,
        mode: DisplayMode
    ) -> DeviceRow {
        DeviceRow(
            deviceId: id,
            name: name,
            address: "127.0.0.1",
            transport: transport,
            status: .connected,
            permission: .control,
            displayMode: mode,
            filesEnabled: true,
            actions: []
        )
    }
}
