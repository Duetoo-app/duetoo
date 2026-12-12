import XCTest
@testable import DuetooCore

final class CaptureStartDecisionTests: XCTestCase {
    func test_publishAllowed_whenGenerationMatchesAndNotStopped() {
        var decision = CaptureStartDecision()
        let generation = decision.beginStart()
        XCTAssertTrue(decision.shouldPublish(generation: generation))
    }

    func test_stopBetweenCheckAndAssign_mustNotPublish() {
        // Models the Round 2 AC-5 race: stop after start completes but
        // before stream is assigned. shouldPublish must be false.
        var decision = CaptureStartDecision()
        let generation = decision.beginStart()
        decision.requestStop()
        XCTAssertFalse(decision.shouldPublish(generation: generation))
    }

    func test_staleGeneration_doesNotPublish() {
        var decision = CaptureStartDecision()
        let first = decision.beginStart()
        _ = decision.beginStart()
        XCTAssertFalse(decision.shouldPublish(generation: first))
    }
}
