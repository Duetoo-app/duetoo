import XCTest
@testable import DuetooCore

final class VirtualDisplayTeardownLedgerTests: XCTestCase {
    func test_failThenSuccessfulRetry_keepsFailedIdPending() {
        var ledger = VirtualDisplayTeardownLedger()
        ledger.track(displayID: 41, key: "mirror-pad")
        // Successful retry owns a new id — must not erase the failed one.
        ledger.markOwned(displayID: 42, key: "mirror-pad")
        XCTAssertTrue(ledger.isPending(displayID: 41))
        XCTAssertFalse(ledger.isPending(displayID: 42))
        XCTAssertEqual(ledger.pendingIDs, [41])
    }

    func test_secondFailure_tracksBothIds() {
        var ledger = VirtualDisplayTeardownLedger()
        ledger.track(displayID: 41, key: "mirror-pad")
        ledger.track(displayID: 42, key: "mirror-pad")
        XCTAssertEqual(ledger.pendingIDs, [41, 42])
    }

    func test_pruneOnlyAfterIdLeavesOnlineList() {
        var ledger = VirtualDisplayTeardownLedger()
        ledger.track(displayID: 41, key: "mirror-pad")
        ledger.markOwned(displayID: 42, key: "mirror-pad")
        // Still online — do not drop tracking.
        XCTAssertTrue(
            ledger.pruneConfirmedGone(onlineDisplayIDs: [41, 42]).isEmpty
        )
        XCTAssertTrue(ledger.isPending(displayID: 41))
        // Left online list — now release tracking.
        XCTAssertEqual(
            ledger.pruneConfirmedGone(onlineDisplayIDs: [42]),
            [41]
        )
        XCTAssertFalse(ledger.isPending(displayID: 41))
    }

    func test_releaseDisposition_keepsRetainUntilDrain() {
        // Bean: track+release back-to-back left retained empty so drain was a
        // no-op. Failure must keep the retain until an explicit drain/release.
        let disposition = VirtualDisplayTeardownLedger.failureDisposition
        XCTAssertTrue(disposition.retainUntilDrain)
        XCTAssertFalse(disposition.releaseImmediately)
    }

    func test_controller_failThenRetry_keepsRetainUntilDrain() {
        let controller = VirtualDisplayTeardownController()
        let failedToken = NSObject()
        controller.trackFailure(
            displayID: 41,
            key: "mirror-pad",
            retain: failedToken
        )
        XCTAssertEqual(controller.retainedIDs, [41])
        XCTAssertTrue(controller.ledger.isPending(displayID: 41))

        // Successful retry for the same key with a new id.
        controller.markOwned(displayID: 42, key: "mirror-pad")
        XCTAssertTrue(
            controller.ledger.isPending(displayID: 41),
            "failed id must stay tracked across retry"
        )
        XCTAssertEqual(
            controller.retainedIDs,
            [41],
            "retain must survive until drain — not cleared by retry"
        )

        XCTAssertTrue(controller.release(displayID: 41))
        XCTAssertTrue(controller.retainedIDs.isEmpty)
        // Tracking remains until the id leaves the online list.
        XCTAssertTrue(controller.ledger.isPending(displayID: 41))
        XCTAssertEqual(
            controller.prune(onlineDisplayIDs: [42]),
            [41]
        )
        XCTAssertFalse(controller.ledger.isPending(displayID: 41))
    }

    func test_controller_drainPendingRetains_andTrackOrphan() {
        let controller = VirtualDisplayTeardownController()
        controller.trackFailure(
            displayID: 41,
            key: "mirror-pad",
            retain: NSObject()
        )
        controller.trackFailure(
            displayID: 42,
            key: "mirror-pad",
            retain: NSObject()
        )
        XCTAssertEqual(controller.retainedIDs, [41, 42])
        controller.drainPendingRetains()
        XCTAssertTrue(controller.retainedIDs.isEmpty)
        XCTAssertEqual(controller.pendingIDs, [41, 42])

        controller.trackOrphan(displayID: 99)
        XCTAssertTrue(controller.ledger.isPending(displayID: 99))
        controller.trackOrphan(displayID: 99) // idempotent
        XCTAssertEqual(controller.ledger.key(for: 99), "orphan-99")
        controller.drainAllRetained()
        XCTAssertTrue(controller.retainedIDs.isEmpty)
    }

    func test_panelMatchesPlacement_mirrorRequiresBoundsAndMainID() {
        let main = DisplayArrangementPolicy.Rect(
            x: 0, y: 0, width: 1920, height: 1080
        )
        XCTAssertFalse(
            DisplayArrangementPolicy.panelMatchesPlacement(
                placement: .hardwareMirrorOfMain,
                isActive: false,
                isHardwareMirrored: true
            ),
            "missing main id / bounds must fail closed"
        )
        XCTAssertTrue(
            DisplayArrangementPolicy.panelMatchesPlacement(
                placement: .hardwareMirrorOfMain,
                isActive: false,
                isHardwareMirrored: true,
                mirrorsDisplayID: 3,
                mainDisplayID: 3,
                panelBounds: main,
                mainBounds: main
            )
        )
    }

    func test_controller_concurrentTrackAndPruneIsThreadSafe() {
        let controller = VirtualDisplayTeardownController()
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "test.teardown.concurrent", attributes: .concurrent)
        for worker in 0..<8 {
            group.enter()
            queue.async {
                for step in 0..<200 {
                    let id = UInt32((worker * 200) + step + 1)
                    let key = "disp-\(worker)"
                    controller.trackFailure(displayID: id, key: key, retain: NSObject())
                    controller.trackPending(displayID: id, key: key)
                    controller.trackOrphan(displayID: id + 10_000)
                    controller.markOwned(displayID: id + 20_000, key: key)
                    _ = controller.pendingIDs
                    _ = controller.pendingKeys
                    _ = controller.retainedIDs
                    _ = controller.prune(onlineDisplayIDs: [id + 20_000])
                }
                group.leave()
            }
        }
        XCTAssertEqual(group.wait(timeout: .now() + 10), .success)
        controller.drainPendingRetains()
        controller.drainAllRetained()
        XCTAssertTrue(controller.retainedIDs.isEmpty)
    }
}
