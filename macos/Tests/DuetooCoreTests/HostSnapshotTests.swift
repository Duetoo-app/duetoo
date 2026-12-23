import Foundation
import XCTest
@testable import DuetooCore

final class HostSnapshotTests: XCTestCase {
    func testEmptySnapshotDefaults() {
        let empty = HostSnapshot.empty
        XCTAssertTrue(empty.deviceRows.isEmpty)
        XCTAssertFalse(empty.isClipboardPaused)
        XCTAssertEqual(empty.pairingWindowRemaining, 0)
        XCTAssertTrue(empty.fileDropTargets.isEmpty)
        XCTAssertTrue(empty.transferSnapshots.isEmpty)
        XCTAssertTrue(empty.clipboardModes.isEmpty)
        XCTAssertTrue(empty.notificationsEnabled.isEmpty)
        XCTAssertTrue(empty.notificationPreviews.isEmpty)
        XCTAssertTrue(empty.telemetryByDevice.isEmpty)
        XCTAssertTrue(empty.latencyMsByDevice.isEmpty)
        XCTAssertTrue(empty.helloByDevice.isEmpty)
    }

    func testBuildAggregatesConnectedPendingAndOfflineDevices() {
        let readyId = Data([0x01, 0x02])
        let pendingId = Data([0x03, 0x04])
        let offlineId = Data([0x05, 0x06])

        let hello = HelloMessage(
            version: 3,
            widthPx: 2560,
            heightPx: 1600,
            densityDpi: 240,
            profiles: [AvcProfile(profile: 100, level: 51)]
        )
        let transfer = TransferSnapshot(
            transferId: Data([0xAA, 0xBB]),
            streamId: 3,
            sanitizedName: "report.pdf",
            fileSize: 1000,
            bytesTransferred: 400,
            state: .transferring,
            direction: .outbound,
            batchIndex: 0,
            batchCount: 1
        )
        let telemetry = DeviceTelemetry(
            formFactor: .tablet,
            batteryPercent: 82,
            isCharging: true,
            modelName: "MatePad 11",
            screenWidthPx: 2560,
            screenHeightPx: 1600,
            orientation: .landscape
        )

        let readySession = HostSnapshotSessionInput(
            deviceId: readyId,
            deviceName: "MatePad",
            remoteAddress: "192.168.1.10",
            transport: .wifi,
            permission: .control,
            isPendingApproval: false,
            isReady: true,
            displayMode: .extend,
            fileTransferNegotiated: true,
            hello: hello,
            latencyMs: 14,
            transferSnapshots: [transfer]
        )
        let pendingSession = HostSnapshotSessionInput(
            deviceId: pendingId,
            deviceName: "Pixel",
            remoteAddress: "192.168.1.11",
            transport: .usbCable,
            permission: .viewOnly,
            isPendingApproval: true,
            isReady: false,
            displayMode: .mirror,
            fileTransferNegotiated: true
        )
        let trusted = [
            TrustRecord(
                deviceId: readyId,
                devicePub: Data([1]),
                name: "MatePad",
                permission: .control,
                createdAt: 1,
                displayMode: .extend
            ),
            TrustRecord(
                deviceId: offlineId,
                devicePub: Data([2]),
                name: "OldTab",
                permission: .viewOnly,
                createdAt: 2,
                displayMode: .mirror
            )
        ]

        let snapshot = HostSnapshot.build(
            sessions: [readySession, pendingSession],
            trusted: trusted,
            extendCapReached: false,
            isClipboardPaused: true,
            pairingWindowRemaining: 42,
            telemetryByDevice: [readyId: telemetry],
            filesEnabled: { $0 == readyId },
            clipboardMode: { id, _ in id == readyId ? .both : .off },
            notificationsEnabled: { id, _ in id == offlineId },
            notificationPreview: { id in id == readyId ? .always : .hideContent }
        )

        XCTAssertEqual(snapshot.deviceRows.count, 3)
        XCTAssertTrue(snapshot.isClipboardPaused)
        XCTAssertEqual(snapshot.pairingWindowRemaining, 42)
        XCTAssertEqual(snapshot.fileDropTargets.map(\.deviceId), [readyId])
        XCTAssertEqual(snapshot.transferSnapshots, [transfer])
        XCTAssertEqual(snapshot.clipboardModes[readyId], .both)
        XCTAssertEqual(snapshot.clipboardModes[pendingId], .off)
        XCTAssertEqual(snapshot.clipboardModes[offlineId], .off)
        XCTAssertEqual(snapshot.notificationsEnabled[readyId], false)
        XCTAssertEqual(snapshot.notificationsEnabled[offlineId], true)
        XCTAssertEqual(snapshot.notificationPreviews[readyId], .always)
        XCTAssertEqual(snapshot.notificationPreviews[offlineId], .hideContent)
        XCTAssertEqual(snapshot.telemetryByDevice[readyId], telemetry)
        XCTAssertNil(snapshot.telemetryByDevice[offlineId])
        XCTAssertEqual(snapshot.latencyMsByDevice[readyId], 14)
        XCTAssertNil(snapshot.latencyMsByDevice[pendingId])
        XCTAssertEqual(snapshot.helloByDevice[readyId], hello)
        XCTAssertNil(snapshot.helloByDevice[offlineId])

        let duplicate = HostSnapshot.build(
            sessions: [readySession, pendingSession],
            trusted: trusted,
            extendCapReached: false,
            isClipboardPaused: true,
            pairingWindowRemaining: 42,
            telemetryByDevice: [readyId: telemetry],
            filesEnabled: { $0 == readyId },
            clipboardMode: { id, _ in id == readyId ? .both : .off },
            notificationsEnabled: { id, _ in id == offlineId },
            notificationPreview: { id in id == readyId ? .always : .hideContent }
        )
        XCTAssertEqual(snapshot, duplicate)
    }
}
