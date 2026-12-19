import XCTest
import DuetooCore

final class TransferPacerTests: XCTestCase {
    func test_healthyAllowsSend() {
        var pacer = TransferPacer()
        XCTAssertTrue(pacer.allowSend(now: 0, videoUnhealthy: false))
    }

    func test_unhealthyPausesWithDoubling() {
        var pacer = TransferPacer()
        XCTAssertFalse(pacer.allowSend(now: 0, videoUnhealthy: true))
        XCTAssertEqual(pacer.pauseUntilMs, 1_000)
        XCTAssertFalse(pacer.allowSend(now: 500, videoUnhealthy: true))
        XCTAssertFalse(pacer.allowSend(now: 1_000, videoUnhealthy: true))
        XCTAssertEqual(pacer.pauseUntilMs, 3_000)
        XCTAssertEqual(pacer.currentPauseMs, 4_000)
        XCTAssertFalse(pacer.allowSend(now: 3_000, videoUnhealthy: true))
        XCTAssertEqual(pacer.currentPauseMs, 4_000)
        XCTAssertEqual(pacer.pauseUntilMs, 7_000)
    }

    func test_recoversAfterHealthySeconds() {
        var pacer = TransferPacer()
        _ = pacer.allowSend(now: 0, videoUnhealthy: true)
        XCTAssertFalse(pacer.allowSend(now: 500, videoUnhealthy: false))
        XCTAssertTrue(pacer.allowSend(now: 1_000, videoUnhealthy: false))
        _ = pacer.allowSend(now: 4_000, videoUnhealthy: false)
        XCTAssertEqual(pacer.currentPauseMs, 1_000)
    }

    func test_roundRobinAcrossDevices() {
        var robin = BulkRoundRobin()
        let a = Data([1])
        let b = Data([2])
        robin.register(a)
        robin.register(b)
        XCTAssertEqual(robin.next { $0 == a || $0 == b }, a)
        XCTAssertEqual(robin.next { $0 == a || $0 == b }, b)
        XCTAssertEqual(robin.next { $0 == a || $0 == b }, a)
    }
}
