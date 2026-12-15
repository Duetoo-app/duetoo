import XCTest
@testable import DuetooCore

final class VirtualDisplayOperationGateTests: XCTestCase {
    func test_releaseDuringCreate_isDeferredUntilEnd() {
        let gate = VirtualDisplayOperationGate()
        XCTAssertTrue(gate.beginCreate())
        XCTAssertTrue(gate.deferIfBusy(.remove(key: "primary-mirror")))
        XCTAssertTrue(gate.isCreateInProgress)
        XCTAssertEqual(gate.deferredOperations, [.remove(key: "primary-mirror")])
        let pending = gate.endCreate()
        XCTAssertFalse(gate.isCreateInProgress)
        XCTAssertEqual(pending, [.remove(key: "primary-mirror")])
        XCTAssertTrue(gate.deferredOperations.isEmpty)
    }

    func test_secondCreateDuringCreate_isDeferred() {
        let gate = VirtualDisplayOperationGate()
        XCTAssertTrue(gate.beginCreate())
        XCTAssertFalse(gate.beginCreate(), "nested create must not begin")
        XCTAssertTrue(
            gate.deferIfBusy(
                .create(
                    key: "extend-a",
                    name: "A",
                    width: 100,
                    height: 100,
                    scale: 2
                )
            )
        )
        let pending = gate.endCreate()
        XCTAssertEqual(
            pending,
            [
                .create(
                    key: "extend-a",
                    name: "A",
                    width: 100,
                    height: 100,
                    scale: 2
                ),
            ]
        )
    }

    func test_reconcileDuringCreate_isDeferred_idleRunsImmediately() {
        let gate = VirtualDisplayOperationGate()
        XCTAssertFalse(gate.deferIfBusy(.reconcile))
        XCTAssertTrue(gate.beginCreate())
        XCTAssertTrue(gate.deferIfBusy(.reconcile))
        XCTAssertEqual(gate.endCreate(), [.reconcile])
    }
}

final class VirtualDisplayCreateOrchestratorTests: XCTestCase {
    func test_releaseDuringCreate_defersRemove_hubRecheckFails() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, index in
            if index == 0 {
                return .ok(41, retain: "panel-41")
            }
            return .failed("unused", id: 0, retain: "x")
        }
        orch.nestedWork = {
            orch.remove(key: "primary-mirror")
        }

        let result = orch.create(key: "primary-mirror")
        XCTAssertEqual(result.ownedDisplayID, 41)
        XCTAssertEqual(orch.panels["primary-mirror"], 41)
        XCTAssertEqual(
            orch.lastDeferredFromCreate,
            [.remove(key: "primary-mirror")]
        )
        XCTAssertFalse(
            DisplayPipelineAcquirePolicy.shouldStartPipeline(
                createdDisplayID: 41,
                stillOwnedDisplayID: nil
            ),
            "after deferred remove runs, hub must not start pipeline"
        )

        orch.runDeferred(orch.lastDeferredFromCreate)
        XCTAssertNil(orch.panels["primary-mirror"])
        XCTAssertFalse(
            DisplayPipelineAcquirePolicy.shouldStartPipeline(
                createdDisplayID: 41,
                stillOwnedDisplayID: orch.panels["primary-mirror"]
            )
        )
    }

    func test_secondCreateDuringCreate_defersAndDoesNotRememberTwice() {
        let orch = VirtualDisplayCreateOrchestrator()
        var calls = 0
        orch.attemptHandler = { key, _ in
            calls += 1
            if key == "primary-mirror" {
                return .ok(10, retain: "p10")
            }
            return .ok(20, retain: "p20")
        }
        orch.nestedWork = {
            _ = orch.create(key: "extend-b")
        }

        let first = orch.create(key: "primary-mirror")
        XCTAssertEqual(first.ownedDisplayID, 10)
        XCTAssertEqual(orch.rememberBuiltInCalls, 1)
        XCTAssertEqual(orch.panels["extend-b"], nil)
        XCTAssertEqual(
            orch.lastDeferredFromCreate.first,
            .create(
                key: "extend-b",
                name: "panel",
                width: 100,
                height: 100,
                scale: 1
            )
        )

        orch.runDeferred(orch.lastDeferredFromCreate)
        XCTAssertEqual(orch.panels["extend-b"], 20)
        XCTAssertEqual(
            orch.rememberBuiltInCalls,
            1,
            "nested create must not re-freeze physical layout"
        )
        XCTAssertEqual(calls, 2)
    }

    func test_managerShaped_failThenRetry_keepsFailedIdAndPromptDrainOnDualFail() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, index in
            if index == 0 {
                return .failed("arrange", id: 41, retain: "r41")
            }
            return .ok(42, retain: "r42")
        }
        let ok = orch.create(key: "primary-mirror")
        XCTAssertEqual(ok.ownedDisplayID, 42)
        XCTAssertEqual(orch.settleAfterFailCalls, 1)
        XCTAssertTrue(orch.teardown.pendingIDs.contains(41))
        XCTAssertFalse(
            orch.teardown.retainedIDs.contains(41),
            "first failure retain drained before retry"
        )
        XCTAssertEqual(orch.panels["primary-mirror"], 42)

        let dual = VirtualDisplayCreateOrchestrator()
        dual.attemptHandler = { _, index in
            .failed("arrange", id: UInt32(50 + index), retain: "r")
        }
        let both = dual.create(key: "primary-mirror")
        XCTAssertNil(both.ownedDisplayID)
        XCTAssertEqual(dual.settleAfterFailCalls, 1)
        XCTAssertTrue(dual.teardown.pendingIDs.contains(50))
        XCTAssertTrue(dual.teardown.pendingIDs.contains(51))
        XCTAssertTrue(
            dual.teardown.retainedIDs.isEmpty,
            "both failed — second retain released promptly"
        )
    }

    func test_acquirePolicy_requiresOwnedPanel() {
        XCTAssertTrue(
            DisplayPipelineAcquirePolicy.shouldStartPipeline(
                createdDisplayID: 7,
                stillOwnedDisplayID: 7
            )
        )
        XCTAssertFalse(
            DisplayPipelineAcquirePolicy.shouldStartPipeline(
                createdDisplayID: 7,
                stillOwnedDisplayID: 8
            )
        )
        XCTAssertFalse(
            DisplayPipelineAcquirePolicy.shouldStartPipeline(
                createdDisplayID: 7,
                stillOwnedDisplayID: nil
            )
        )
    }
}
