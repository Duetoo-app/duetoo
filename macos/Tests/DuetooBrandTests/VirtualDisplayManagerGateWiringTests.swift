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

    func test_whenCreateIdle_delegatesToOperationGateWhenIdle() throws {
        let text = try managerSource
        XCTAssertTrue(
            text.contains("func whenCreateIdle("),
            "Manager must expose whenCreateIdle for Hub busy retries"
        )
        XCTAssertTrue(
            text.contains("ops.whenIdle(work)"),
            "whenCreateIdle must delegate to tested VirtualDisplayOperationGate"
        )
    }

    func test_hubBusyRetry_usesCoreBusyRetryAndWhenCreateIdle() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Duetoo/DisplayPipelineHub.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(
            text.contains("DisplayPipelineBusyRetry.enqueue"),
            "Hub must delegate busy retry to tested DuetooCore helper"
        )
        XCTAssertTrue(
            text.contains("whenCreateIdle"),
            "Hub must schedule retries on Manager.whenCreateIdle (gate idle)"
        )
        XCTAssertFalse(
            text.contains("DispatchQueue.main.async { [weak self] in\n            self?.acquire("),
            "Hub must not bare-async acquire retries (Bean Round 8 B1)"
        )
        XCTAssertTrue(
            text.contains("isSourceBound(sourceId)"),
            "Hub acquire must check binding before create (Round 8 c)"
        )
        XCTAssertTrue(
            text.contains("DisplayPipelineAcquirePolicy.shouldAcquire"),
            "bound check must use tested Core policy"
        )
        XCTAssertTrue(
            text.contains("invalidatePendingStart()"),
            "Hub release must sync-invalidate in-flight capture start"
        )
    }

    func test_screenCaptureChecksGenerationBeforeBindAndFrames() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Duetoo/ScreenCaptureManager.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(
            text.contains("abortSetupIfInvalidated("),
            "setup must abort via generation token before SC bind"
        )
        XCTAssertTrue(
            text.contains("shouldAcceptFrames()"),
            "sample/encode must drop frames after stop"
        )
        XCTAssertTrue(
            text.contains("func invalidatePendingStart()"),
            "Hub must be able to sync-invalidate pending start"
        )
        guard let bindCall = text.range(of: "logCaptureBind(display:") else {
            return XCTFail("Capture bind must go through logCaptureBind")
        }
        let beforeBind = text[..<bindCall.lowerBound]
        XCTAssertTrue(
            beforeBind.contains("before-startCapture"),
            "generation check must run immediately before Capture bind log"
        )
    }

    func test_hubTracksPendingStartsForReleaseInvalidate() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Duetoo/DisplayPipelineHub.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(
            text.contains("pendingStarts"),
            "Hub must track in-flight capture starts"
        )
        XCTAssertTrue(
            text.contains("pending.invalidatePendingStart()"),
            "release must invalidate pending start before pipeline insert"
        )
    }

    func test_managerSchedulesTeardownConfirmPoll() throws {
        let text = try managerSource
        XCTAssertTrue(
            text.contains("scheduleTeardownConfirmPoll()"),
            "Manager must poll teardown confirm after remove"
        )
        XCTAssertTrue(
            text.contains("VirtualDisplayTeardownConfirmPolicy"),
            "poll must use tested Core policy"
        )
    }

    func test_arrangerMirrorSettleIsCheap_a1Expected() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Duetoo/VirtualDisplayArranger.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(
            text.contains("DisplaySettle.wait(0.05)"),
            "long mirror settle removed — cheap pump only"
        )
        XCTAssertFalse(
            text.contains("DisplaySettle.wait(0.35)"),
            "0.35s settle did not help a0 on MatePad"
        )
        XCTAssertTrue(
            text.contains("a0→a1 retry is the expected Mirror path"),
            "document a1 as expected first-success path"
        )
    }
}
