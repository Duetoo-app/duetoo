import XCTest
import DuetooCore

final class FileTransferPolicyTests: XCTestCase {
    func test_defaultOnAndToggle() {
        let store = InMemoryFileTransferSettingsStore()
        let settings = FileTransferSettings(store: store) { _ in
            TrustRecord(
                deviceId: Data([1]),
                devicePub: Data(repeating: 1, count: 65),
                name: "t",
                permission: .control,
                createdAt: 10
            )
        }
        let device = Data([1])
        XCTAssertTrue(settings.isEnabled(deviceId: device))
        settings.setEnabled(false, deviceId: device, epoch: TrustEpoch(rawValue: 10))
        XCTAssertFalse(settings.isEnabled(deviceId: device))

        let registry = ControlPolicyRegistry()
        FileTransferPolicy.register(in: registry, settings: settings)
        XCTAssertFalse(
            registry.allows(
                capabilityId: ControlCapabilityId.fileTransfer,
                direction: .inbound,
                deviceId: device,
                permission: .viewOnly
            )
        )
        settings.setEnabled(true, deviceId: device, epoch: TrustEpoch(rawValue: 10))
        XCTAssertTrue(
            registry.allows(
                capabilityId: ControlCapabilityId.fileTransfer,
                direction: .outbound,
                deviceId: device,
                permission: .viewOnly
            )
        )
    }

    func test_staleEpochTreatedAsUnsetDefaultOn() {
        let store = InMemoryFileTransferSettingsStore()
        let settings = FileTransferSettings(store: store) { _ in
            TrustRecord(
                deviceId: Data([1]),
                devicePub: Data(repeating: 1, count: 65),
                name: "t",
                permission: .control,
                createdAt: 99
            )
        }
        let device = Data([1])
        settings.setEnabled(false, deviceId: device, epoch: TrustEpoch(rawValue: 10))
        XCTAssertTrue(settings.isEnabled(deviceId: device))
    }
}

final class FileBatchTests: XCTestCase {
    func test_batchRules() {
        var tracker = FileBatchTracker()
        let device = Data([1])
        let batch = Data(repeating: 2, count: 8)
        let first = FileOffer(
            transferId: Data(repeating: 1, count: 16),
            batchId: batch,
            batchIndex: 0,
            batchCount: 2,
            batchTotalSize: 20,
            fileSize: 10,
            modifiedMillis: 0,
            hashAlgo: 1,
            flags: 0,
            name: "a",
            mime: ""
        )
        XCTAssertNil(tracker.validateOffer(deviceId: device, offer: first, now: 0))
        tracker.markAccepted(deviceId: device, batchId: batch, now: 1)
        let second = FileOffer(
            transferId: Data(repeating: 3, count: 16),
            batchId: batch,
            batchIndex: 1,
            batchCount: 2,
            batchTotalSize: 20,
            fileSize: 10,
            modifiedMillis: 0,
            hashAlgo: 1,
            flags: 0,
            name: "b",
            mime: ""
        )
        XCTAssertNil(tracker.validateOffer(deviceId: device, offer: second, now: 2))
        let badIndex = FileOffer(
            transferId: Data(repeating: 4, count: 16),
            batchId: Data(repeating: 9, count: 8),
            batchIndex: 1,
            batchCount: 2,
            batchTotalSize: 10,
            fileSize: 5,
            modifiedMillis: 0,
            hashAlgo: 1,
            flags: 0,
            name: "c",
            mime: ""
        )
        XCTAssertEqual(
            tracker.validateOffer(deviceId: device, offer: badIndex, now: 3),
            FileTransferErrorCode.batchViolation
        )
    }
}

final class TransferListPresenterTests: XCTestCase {
    func test_rowsAndTargets() {
        let snap = TransferSnapshot(
            transferId: Data(repeating: 1, count: 16),
            streamId: 2,
            sanitizedName: "a.pdf",
            fileSize: 100,
            bytesTransferred: 50,
            state: .transferring,
            direction: .inbound,
            batchIndex: 0,
            batchCount: 1
        )
        let rows = TransferListPresenter.rows(from: [snap], speedBytesPerSec: 2_000_000)
        XCTAssertEqual(rows.first?.progress, 0.5)
        XCTAssertTrue(rows.first?.subtitle.contains("MB/s") == true)

        let targets = FileDropTargetsPresenter.rows(devices: [
            FileDropDeviceInput(
                id: Data([1]), name: "MatePad", hasCapability: true, filesEnabled: true
            ),
            FileDropDeviceInput(
                id: Data([2]), name: "realme", hasCapability: true, filesEnabled: true
            ),
            FileDropDeviceInput(
                id: Data([3]), name: "Old", hasCapability: false, filesEnabled: true
            )
        ])
        XCTAssertEqual(targets.first?.title, "All devices")
        XCTAssertTrue(targets.contains { $0.detail.contains("Update Duetoo") })
    }
}
