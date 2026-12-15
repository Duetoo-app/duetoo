import XCTest
#if canImport(Foundation)
import Foundation
#endif

/// Bean Round 7 NB2: removing gate calls from `VirtualDisplayManager` must
/// fail a test. Manager is CG-heavy, so this is a source-wiring seam (same
/// pattern as `CommonModeTimerWiringTests`) rather than a live CG harness.
final class VirtualDisplayManagerGateWiringTests: XCTestCase {
    private var managerSource: String {
        get throws {
            let url = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Sources/Duetoo/VirtualDisplayManager.swift")
            return try String(contentsOf: url, encoding: .utf8)
        }
    }

    func test_createDisplayDetailed_beginsExclusiveAndEndsInDefer() throws {
        let text = try managerSource
        XCTAssertTrue(
            text.contains("func createDisplayDetailed("),
            "createDisplayDetailed must exist"
        )
        // begin + defer { end } — not a bare end after the body only.
        XCTAssertTrue(
            text.contains("ops.beginExclusive()"),
            "create must take the exclusive gate"
        )
        XCTAssertTrue(
            text.contains("ops.endExclusive()"),
            "create must release the exclusive gate"
        )
        // Narrow window: defer wrapping endExclusive near create entry.
        guard let createRange = text.range(of: "func createDisplayDetailed(") else {
            return XCTFail("createDisplayDetailed missing")
        }
        let afterCreate = text[createRange.lowerBound...]
        guard let performRange = afterCreate.range(
            of: "func performCreateDisplayDetailed("
        ) else {
            return XCTFail("performCreateDisplayDetailed missing")
        }
        let createBody = String(afterCreate[..<performRange.lowerBound])
        XCTAssertTrue(
            createBody.contains("defer {"),
            "endExclusive must run in defer so early returns still clear the gate"
        )
        XCTAssertTrue(
            createBody.contains("ops.endExclusive()"),
            "create defer must call endExclusive"
        )
        XCTAssertTrue(
            createBody.contains("ops.beginExclusive()"),
            "create body must beginExclusive before work"
        )
    }

    func test_removeDisplayNow_holdsExclusiveAcrossSettle() throws {
        let text = try managerSource
        guard let start = text.range(of: "private func removeDisplayNow(key: String)") else {
            return XCTFail("removeDisplayNow missing")
        }
        let after = text[start.lowerBound...]
        let endMarker = "func removeAllDisplays()"
        let end = after.range(of: endMarker)?.lowerBound ?? after.endIndex
        let body = String(after[..<end])
        XCTAssertTrue(
            body.contains("withExclusiveWait("),
            "removeDisplayNow settle/arrange must hold exclusive (Bean R7 NB1)"
        )
        XCTAssertTrue(
            body.contains("DisplaySettle.wait"),
            "removeDisplayNow must settle under the exclusive wait"
        )
    }

    func test_reconcileAfterReconfigurationNow_holdsExclusive() throws {
        let text = try managerSource
        guard let start = text.range(
            of: "private func reconcileAfterReconfigurationNow()"
        ) else {
            return XCTFail("reconcileAfterReconfigurationNow missing")
        }
        let after = text[start.lowerBound...]
        let endMarker = "private func withExclusiveWait("
        let end = after.range(of: endMarker)?.lowerBound ?? after.endIndex
        let body = String(after[..<end])
        XCTAssertTrue(
            body.contains("withExclusiveWait("),
            "reconcileAfterReconfigurationNow must hold exclusive (Bean R7 NB1)"
        )
    }

    func test_withExclusiveWait_beginsAndEndsExclusiveInDefer() throws {
        let text = try managerSource
        guard let start = text.range(of: "private func withExclusiveWait(") else {
            return XCTFail("withExclusiveWait missing")
        }
        let body = String(text[start.lowerBound...].prefix(900))
        XCTAssertTrue(body.contains("ops.beginExclusive()"))
        XCTAssertTrue(body.contains("defer {"))
        XCTAssertTrue(body.contains("ops.endExclusive()"))
    }
}
