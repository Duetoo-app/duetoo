import XCTest
@testable import DuetooCore

final class DeferredStartGateTests: XCTestCase {
    private typealias Gate = DeferredStartGate<String>

    func test_startRunsImmediatelyWhenNothingIsTearingDown() {
        var gate = Gate()

        XCTAssertEqual(gate.requestStart("a"), .startNow)
        XCTAssertNil(gate.pendingStart)
    }

    func test_startDuringTeardownIsDeferredThenReplayedOnce() {
        var gate = Gate()
        gate.beginTeardown()

        XCTAssertEqual(gate.requestStart("a"), .deferred)
        XCTAssertEqual(gate.endTeardown(), "a")
        XCTAssertNil(gate.endTeardown())
    }

    func test_latestDeferredStartWins() {
        var gate = Gate()
        gate.beginTeardown()
        _ = gate.requestStart("a")
        _ = gate.requestStart("b")

        XCTAssertEqual(gate.endTeardown(), "b")
    }

    func test_startWaitsForTheLastOfSeveralTeardowns() {
        var gate = Gate()
        gate.beginTeardown()
        gate.beginTeardown()
        _ = gate.requestStart("a")

        XCTAssertNil(gate.endTeardown())
        XCTAssertTrue(gate.isTearingDown)
        XCTAssertEqual(gate.endTeardown(), "a")
        XCTAssertFalse(gate.isTearingDown)
    }

    func test_stopCancelsAStartThatWasWaiting() {
        var gate = Gate()
        gate.beginTeardown()
        _ = gate.requestStart("a")
        gate.cancelPendingStart()

        XCTAssertNil(gate.endTeardown())
    }

    func test_startAfterTeardownEndedRunsImmediately() {
        var gate = Gate()
        gate.beginTeardown()
        _ = gate.endTeardown()

        XCTAssertEqual(gate.requestStart("a"), .startNow)
    }

    func test_unbalancedEndTeardownStaysIdle() {
        var gate = Gate()

        XCTAssertNil(gate.endTeardown())
        XCTAssertFalse(gate.isTearingDown)
    }
}

@MainActor
final class BoundedWaitTests: XCTestCase {
    func test_returnsTrueWhenTheOperationFinishesInTime() async {
        let finished = await BoundedWait.run(timeout: 1) {}

        XCTAssertTrue(finished)
    }

    func test_returnsFalseWhenTheOperationNeverFinishes() async {
        let box = Box()
        let waiting = Task {
            let finished = await BoundedWait.run(timeout: 0.05) {
                await withCheckedContinuation { box.hold($0) }
            }
            box.set(finished)
        }
        try? await Task.sleep(nanoseconds: 400_000_000)

        XCTAssertEqual(box.result, false)
        box.release()
        await waiting.value
    }
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool?
    private var held: CheckedContinuation<Void, Never>?

    var result: Bool? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func set(_ value: Bool) {
        lock.lock()
        stored = value
        lock.unlock()
    }

    func hold(_ continuation: CheckedContinuation<Void, Never>) {
        lock.lock()
        held = continuation
        lock.unlock()
    }

    func release() {
        lock.lock()
        let continuation = held
        held = nil
        lock.unlock()
        continuation?.resume()
    }
}
