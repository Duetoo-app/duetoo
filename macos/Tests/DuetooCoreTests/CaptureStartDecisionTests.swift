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

    /// MatePad Round 8: stop before SC bind must abort setup AND frames.
    func test_stopBeforeBind_abortsSetupAndRejectsFrames() {
        var decision = CaptureStartDecision()
        let generation = decision.beginStart()
        XCTAssertTrue(decision.shouldContinueSetup(generation: generation))
        decision.requestStop()
        XCTAssertFalse(decision.shouldContinueSetup(generation: generation))
        XCTAssertFalse(decision.shouldPublish(generation: generation))
        XCTAssertFalse(decision.shouldAcceptFrames())
    }

    func test_markPublished_thenStop_rejectsFrames() {
        var decision = CaptureStartDecision()
        let generation = decision.beginStart()
        decision.markPublished(generation: generation)
        XCTAssertTrue(decision.shouldAcceptFrames())
        decision.requestStop()
        XCTAssertFalse(decision.shouldAcceptFrames())
    }

    func test_markPublished_ignoredWhenAlreadyStopped() {
        var decision = CaptureStartDecision()
        let generation = decision.beginStart()
        decision.requestStop()
        decision.markPublished(generation: generation)
        XCTAssertEqual(decision.publishedGeneration, 0)
        XCTAssertFalse(decision.shouldAcceptFrames())
    }

    /// MatePad Round 8: release during SCShareableContent await — setup must
    /// abort before bind log and frames must stay rejected.
    func test_matePadRace_stopDuringDeferredSetup_noBindNoFrames() {
        var decision = CaptureStartDecision()
        let generation = decision.beginStart()
        // ... await SCShareableContent ...
        decision.requestStop()
        XCTAssertFalse(
            decision.shouldContinueSetup(generation: generation),
            "must abort before Capture bind / startCapture"
        )
        decision.markPublished(generation: generation)
        XCTAssertFalse(decision.shouldAcceptFrames())
        XCTAssertEqual(decision.publishedGeneration, 0)
    }
}
