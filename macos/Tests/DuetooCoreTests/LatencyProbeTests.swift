import XCTest
@testable import DuetooCore

final class LatencyProbeTests: XCTestCase {
    func test_disabledProbe_isNoOp() {
        var probe = LatencyProbe(enabled: false, nowMs: { 0 })
        probe.record(stage: .captureToEncode, durationMs: 40)
        probe.record(stage: .encodeToSend, durationMs: 10)
        XCTAssertNil(probe.percentile(0.5, stage: .captureToEncode))
        XCTAssertNil(probe.snapshot()[.captureToEncode])
    }

    func test_recordsSamples_andReportsKnownPercentiles() {
        let clock = 0.0
        var probe = LatencyProbe(enabled: true, nowMs: { clock })
        // Odd count: p50 is middle; p95 near the high end.
        let values = [10.0, 20.0, 30.0, 40.0, 100.0]
        for value in values {
            probe.record(stage: .captureToEncode, durationMs: value)
        }
        XCTAssertEqual(probe.percentile(0.5, stage: .captureToEncode), 30.0)
        XCTAssertEqual(probe.percentile(0.95, stage: .captureToEncode), 100.0)

        let snap = probe.snapshot()
        XCTAssertEqual(snap[.captureToEncode]?.p50, 30.0)
        XCTAssertEqual(snap[.captureToEncode]?.p95, 100.0)
        XCTAssertNil(snap[.encodeToSend])
    }

    func test_slidingWindow_dropsOldestBeyondCapacity() {
        var probe = LatencyProbe(
            enabled: true,
            windowSize: 3,
            nowMs: { 0 }
        )
        probe.record(stage: .encodeToSend, durationMs: 1)
        probe.record(stage: .encodeToSend, durationMs: 2)
        probe.record(stage: .encodeToSend, durationMs: 3)
        probe.record(stage: .encodeToSend, durationMs: 50)
        // Window holds [2, 3, 50] — p50 is 3.
        XCTAssertEqual(probe.percentile(0.5, stage: .encodeToSend), 3.0)
        XCTAssertEqual(probe.sampleCount(stage: .encodeToSend), 3)
    }

    func test_markInterval_usesInjectedClock() {
        var clock = 100.0
        var probe = LatencyProbe(enabled: true, nowMs: { clock })
        let token = probe.beginInterval(stage: .captureToEncode)
        clock = 145.5
        probe.endInterval(token)
        let p50 = probe.percentile(0.5, stage: .captureToEncode)
        XCTAssertEqual(p50 ?? -1, 45.5, accuracy: 0.001)
    }

    func test_disabledBeginInterval_producesNoSamples() {
        var clock = 0.0
        var probe = LatencyProbe(enabled: false, nowMs: { clock })
        let token = probe.beginInterval(stage: .encodeToSend)
        clock = 50
        probe.endInterval(token)
        XCTAssertEqual(probe.sampleCount(stage: .encodeToSend), 0)
    }
}
