import XCTest
@testable import DuetooCore

final class CaptureQueueConfigTests: XCTestCase {
    func test_queueDepth_defaultsToApprovedConstant() {
        // Spec 013 Decision 3: queueDepth = 2 (from 3).
        XCTAssertEqual(CaptureQueueConfig.queueDepth, 2)
    }

    func test_targetFrameRate_isSixty() {
        XCTAssertEqual(CaptureQueueConfig.targetFrameRate, 60)
    }

    func test_sampleHandlerQueueLabel_isDedicatedNotMain() {
        XCTAssertEqual(
            CaptureQueueConfig.sampleHandlerQueueLabel,
            "com.duetoo.capture"
        )
        XCTAssertFalse(
            CaptureQueueConfig.sampleHandlerQueueLabel.contains("main")
        )
    }

    func test_latencyBudgets_matchDecision1() {
        XCTAssertEqual(CaptureQueueConfig.baselineMedianMs, 80)
        XCTAssertEqual(CaptureQueueConfig.baselineP95Ms, 120)
        XCTAssertEqual(CaptureQueueConfig.hdmiMedianMs, 100)
        XCTAssertEqual(CaptureQueueConfig.hdmiP95Ms, 150)
        XCTAssertEqual(CaptureQueueConfig.minimumAverageFps, 55)
    }

    func test_latencyProbeUserDefaultsKey() {
        XCTAssertEqual(
            CaptureQueueConfig.latencyProbeUserDefaultsKey,
            "duetoo.latencyProbe"
        )
    }
}
