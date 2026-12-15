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

    func test_secondCreateDuringCreate_beginFails() {
        let gate = VirtualDisplayOperationGate()
        XCTAssertTrue(gate.beginCreate())
        XCTAssertFalse(gate.beginCreate(), "nested create must not begin")
        XCTAssertEqual(gate.endCreate(), [])
    }

    func test_reconcileDuringCreate_isDeferred_idleRunsImmediately() {
        let gate = VirtualDisplayOperationGate()
        XCTAssertFalse(gate.deferIfBusy(.reconcile))
        XCTAssertTrue(gate.beginCreate())
        XCTAssertTrue(gate.deferIfBusy(.reconcile))
        XCTAssertEqual(gate.endCreate(), [.reconcile])
    }

    func test_deferredOpsSafeAfterCreate_dropsCreates() {
        let ops: [VirtualDisplayOperationGate.DeferredOperation] = [
            .create(key: "a", name: "A", width: 1, height: 1, scale: 1),
            .remove(key: "b"),
            .reconcile,
            .removeAll,
        ]
        XCTAssertEqual(
            DisplayPipelineAcquirePolicy.deferredOpsSafeAfterCreate(ops),
            [.remove(key: "b"), .reconcile, .removeAll]
        )
    }

    func test_createStatus_busyIsNotFailure() {
        XCTAssertTrue(VirtualDisplayCreateStatus.busy.shouldRetryAcquire)
        XCTAssertFalse(VirtualDisplayCreateStatus.busy.shouldAlertFailure)
        XCTAssertTrue(
            VirtualDisplayCreateStatus.failed("x").shouldAlertFailure
        )
        XCTAssertEqual(
            DisplayPipelineAcquirePolicy.busyRetryBudget(afterBusyAttempts: 0),
            8
        )
        XCTAssertEqual(
            DisplayPipelineAcquirePolicy.busyRetryBudget(afterBusyAttempts: 8),
            0
        )
        XCTAssertFalse(
            DisplayPipelineAcquirePolicy.shouldAcquire(sourceStillBound: false)
        )
        XCTAssertTrue(
            DisplayPipelineAcquirePolicy.shouldAcquire(sourceStillBound: true)
        )
    }

    func test_whenIdle_runsImmediatelyIfIdle_queuesUntilEndExclusive() {
        let gate = VirtualDisplayOperationGate()
        var ran = 0
        gate.whenIdle { ran += 1 }
        XCTAssertEqual(ran, 1)
        XCTAssertTrue(gate.beginExclusive())
        gate.whenIdle { ran += 10 }
        XCTAssertEqual(ran, 1)
        XCTAssertEqual(gate.idleWaiterCount, 1)
        _ = gate.endExclusive()
        XCTAssertEqual(ran, 11)
        XCTAssertEqual(gate.idleWaiterCount, 0)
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

    func test_secondCreateDuringCreate_returnsBusy_noDeferredOrphanCreate() {
        let orch = VirtualDisplayCreateOrchestrator()
        var nestedStatus: VirtualDisplayCreateStatus?
        orch.attemptHandler = { key, _ in
            if key == "primary-mirror" {
                return .ok(10, retain: "p10")
            }
            return .ok(20, retain: "p20")
        }
        orch.nestedWork = {
            nestedStatus = orch.create(key: "extend-b").status
        }

        let first = orch.create(key: "primary-mirror")
        XCTAssertEqual(first.ownedDisplayID, 10)
        XCTAssertEqual(nestedStatus, .busy)
        XCTAssertEqual(orch.rememberBuiltInCalls, 1)
        XCTAssertNil(orch.panels["extend-b"])
        XCTAssertFalse(
            orch.lastDeferredFromCreate.contains {
                if case .create = $0 { return true }
                return false
            },
            "must not auto-create deferred panels (hub retries)"
        )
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

    /// Bean Round 7/8 B1: second acquire mid-create → busy → gate-idle retry
    /// → one panel and one pipeline per device, no alert, no orphan.
    func test_secondAcquireMidCreate_onePanelOnePipelinePerDeviceNoAlert() {
        let orch = VirtualDisplayCreateOrchestrator()
        var nextID: UInt32 = 10
        orch.attemptHandler = { _, _ in
            let id = nextID
            nextID += 1
            return .ok(id, retain: "r\(id)")
        }
        let hub = HubAcquireSimulator(orch: orch)
        hub.bindSource("primary-mirror")
        hub.bindSource("extend-b")
        var nestedOnce = false
        orch.nestedWork = {
            guard !nestedOnce else { return }
            nestedOnce = true
            hub.acquire(key: "extend-b")
        }

        hub.acquire(key: "primary-mirror")
        // whenIdle fires from endExclusive inside create — no manual flush.
        XCTAssertEqual(hub.pipelines["primary-mirror"], 10)
        XCTAssertEqual(hub.pipelines.count, 2, "\(hub.pipelines) alerts=\(hub.alerts)")
        XCTAssertEqual(orch.panels.count, 2)
        XCTAssertEqual(Set(hub.pipelines.keys), Set(orch.panels.keys))
        XCTAssertEqual(hub.pipelines["extend-b"], orch.panels["extend-b"])
        XCTAssertTrue(hub.alerts.isEmpty, "alerts=\(hub.alerts)")
        XCTAssertFalse(hub.scheduledRetries.isEmpty)
    }

    /// Bean Round 8 B1: retry must not run while create still holds the gate
    /// (bare main.async would re-enter during DisplaySettle and burn budget).
    func test_busyRetry_whileCreateInFlight_waitsForGateIdle_onePipelineNoAlert() {
        let orch = VirtualDisplayCreateOrchestrator()
        var nextID: UInt32 = 10
        orch.attemptHandler = { _, _ in
            let id = nextID
            nextID += 1
            return .ok(id, retain: "r\(id)")
        }
        let hub = HubAcquireSimulator(orch: orch)
        hub.bindSource("primary-mirror")
        hub.bindSource("extend-b")
        var midFlightPipeline = false
        var midFlightAlert = false
        var midFlightWaiters = 0
        var nestedOnce = false
        orch.nestedWork = {
            guard !nestedOnce else { return }
            nestedOnce = true
            XCTAssertTrue(orch.gate.isCreateInProgress)
            hub.acquire(key: "extend-b")
            midFlightWaiters = orch.gate.idleWaiterCount
            // Old bug: flushing async retries mid-create.
            hub.flushRetries()
            midFlightPipeline = hub.pipelines["extend-b"] != nil
            midFlightAlert = !hub.alerts.isEmpty
        }

        hub.acquire(key: "primary-mirror")

        XCTAssertGreaterThan(midFlightWaiters, 0, "retry must queue on gate")
        XCTAssertFalse(midFlightPipeline, "must not finish pipeline mid-create")
        XCTAssertFalse(midFlightAlert, "must not alert mid-create")
        XCTAssertEqual(hub.pipelines.count, 1 + 1, "\(hub.pipelines)")
        XCTAssertEqual(orch.panels.count, 2)
        XCTAssertEqual(hub.pipelines["extend-b"], orch.panels["extend-b"])
        XCTAssertTrue(hub.alerts.isEmpty, "alerts=\(hub.alerts)")
    }

    /// Bean Round 8 (c): unbound device must not create / retry.
    func test_acquire_skipsWhenSourceUnbound_noPanelNoRetry() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, _ in .ok(3, retain: "r") }
        let hub = HubAcquireSimulator(orch: orch)
        // Not bound.
        hub.acquire(key: "extend-a")
        XCTAssertTrue(hub.pipelines.isEmpty)
        XCTAssertTrue(orch.panels.isEmpty)
        XCTAssertTrue(hub.scheduledRetries.isEmpty)
        XCTAssertTrue(hub.alerts.isEmpty)
    }

    func test_busyRetry_skipsWhenUnboundBeforeIdleFires() {
        let orch = VirtualDisplayCreateOrchestrator()
        var nextID: UInt32 = 10
        orch.attemptHandler = { _, _ in
            let id = nextID
            nextID += 1
            return .ok(id, retain: "r\(id)")
        }
        let hub = HubAcquireSimulator(orch: orch)
        hub.bindSource("primary-mirror")
        hub.bindSource("extend-b")
        var nestedOnce = false
        orch.nestedWork = {
            guard !nestedOnce else { return }
            nestedOnce = true
            hub.acquire(key: "extend-b")
            hub.releaseSource("extend-b")
        }
        hub.acquire(key: "primary-mirror")
        XCTAssertNil(hub.pipelines["extend-b"])
        XCTAssertNil(orch.panels["extend-b"])
        XCTAssertTrue(hub.alerts.isEmpty)
    }

    /// Mid-create disconnect: release between create ok and capture bind →
    /// no Capture bind, no encoded frame (Bean Round 7 / Mostafa force-stop).
    func test_releaseBetweenAcquireAndCapture_noBindNoEncode() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, _ in .ok(41, retain: "r41") }
        let hub = HubAcquireSimulator(orch: orch)
        hub.bindSource("primary-mirror")
        hub.betweenAcquireAndCapture = { key in
            hub.releaseSource(key)
        }
        hub.acquire(key: "primary-mirror")
        XCTAssertTrue(hub.captureBinds.isEmpty)
        XCTAssertTrue(hub.encodedFrames.isEmpty)
        XCTAssertTrue(hub.pipelines.isEmpty)
        XCTAssertNil(orch.panels["primary-mirror"])
        XCTAssertTrue(hub.alerts.isEmpty)
    }

    /// Back-key variant: release after a brief bind attempt still must not
    /// leave an owned panel encoding (no frame after stop).
    func test_releaseAfterCaptureStopped_abortsBeforeEncode() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, _ in .ok(7, retain: "r7") }
        let hub = HubAcquireSimulator(orch: orch)
        hub.bindSource("extend-a")
        var released = false
        hub.betweenAcquireAndCapture = { key in
            // Simulate "Screen capture stopped" then late bind race.
            hub.releaseSource(key)
            released = true
        }
        hub.acquire(key: "extend-a")
        XCTAssertTrue(released)
        XCTAssertTrue(hub.captureBinds.isEmpty)
        XCTAssertTrue(hub.encodedFrames.isEmpty)
        XCTAssertTrue(
            DisplayPipelineAcquirePolicy.shouldBindCapture(
                sourceStillBound: false,
                createdDisplayID: 7,
                stillOwnedDisplayID: 7
            ) == false
        )
    }

    /// MatePad Round 8: release after beginStart (during deferred SC setup)
    /// must use real CaptureStartDecision — no bind, no encode.
    func test_releaseDuringDeferredCaptureSetup_usesCaptureStartDecision() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, _ in .ok(58, retain: "r58") }
        let hub = HubAcquireSimulator(orch: orch)
        hub.bindSource("primary-mirror")
        hub.betweenStartAndBind = { key in
            hub.releaseSource(key)
        }
        hub.acquire(key: "primary-mirror")
        XCTAssertTrue(hub.captureBinds.isEmpty)
        XCTAssertTrue(hub.encodedFrames.isEmpty)
        XCTAssertTrue(hub.pipelines.isEmpty)
        let decision = hub.captureDecisions["primary-mirror"]
        XCTAssertNotNil(decision)
        XCTAssertTrue(decision?.stopRequested == true)
        XCTAssertFalse(decision?.shouldAcceptFrames() ?? true)
    }

    func test_removeSettle_holdsExclusiveGate() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.removeNeedsSettle = true
        orch.attemptHandler = { _, _ in .ok(1, retain: "r") }
        _ = orch.create(key: "a")
        orch.remove(key: "a")
        XCTAssertEqual(orch.exclusiveWaitSessions, 1)
    }

    func test_reconcile_holdsExclusive_andDeferredRemoveAll() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, _ in .ok(9, retain: "r") }
        _ = orch.create(key: "a")
        _ = orch.create(key: "b")
        XCTAssertEqual(orch.panels.count, 2)
        orch.reconcile()
        XCTAssertEqual(orch.exclusiveWaitSessions, 1)
        orch.runDeferred([
            .create(key: "c", name: "C", width: 1, height: 1, scale: 1),
            .removeAll,
            .reconcile,
        ])
        XCTAssertTrue(orch.panels.isEmpty)
        XCTAssertGreaterThanOrEqual(orch.exclusiveWaitSessions, 2)
    }

    func test_hubAcquire_alertsOnRealFailure_andExhaustedBusy() {
        let failOrch = VirtualDisplayCreateOrchestrator()
        failOrch.attemptHandler = { _, _ in
            .failed("boom", id: 1, retain: "r")
        }
        let failHub = HubAcquireSimulator(orch: failOrch)
        failHub.bindSource("a")
        failHub.acquire(key: "a")
        XCTAssertEqual(failHub.alerts, ["boom"])
        XCTAssertTrue(failHub.pipelines.isEmpty)

        let busyOrch = VirtualDisplayCreateOrchestrator()
        busyOrch.attemptHandler = { _, _ in .ok(1, retain: "r") }
        let busyHub = HubAcquireSimulator(orch: busyOrch)
        busyHub.bindSource("x")
        XCTAssertTrue(busyOrch.gate.beginExclusive())
        busyHub.acquire(key: "x")
        XCTAssertEqual(busyHub.scheduledRetries, ["x"])
        // Mid-create flush must not burn retries (Round 8 B1).
        busyHub.flushRetries()
        XCTAssertTrue(busyHub.alerts.isEmpty)
        XCTAssertTrue(busyHub.pipelines.isEmpty)
        _ = busyOrch.gate.endExclusive()
        XCTAssertEqual(busyHub.pipelines["x"], 1)
        XCTAssertTrue(busyHub.alerts.isEmpty)
    }

    func test_hubAcquire_skipsPipelineWhenOwnershipLost() {
        let orch = VirtualDisplayCreateOrchestrator()
        orch.attemptHandler = { _, _ in .ok(5, retain: "r") }
        let hub = HubAcquireSimulator(orch: orch)
        hub.bindSource("a")
        hub.betweenAcquireAndCapture = { _ in
            orch.remove(key: "a")
        }
        hub.acquire(key: "a")
        XCTAssertTrue(hub.pipelines.isEmpty)
        XCTAssertTrue(hub.captureBinds.isEmpty)
        XCTAssertTrue(hub.alerts.isEmpty)
    }

    func test_createStatus_accessors() {
        XCTAssertEqual(VirtualDisplayCreateStatus.ok(3).displayID, 3)
        XCTAssertNil(VirtualDisplayCreateStatus.busy.displayID)
        XCTAssertNil(VirtualDisplayCreateStatus.failed("e").displayID)
        XCTAssertEqual(
            VirtualDisplayCreateStatus.failed("e").failureReason,
            "e"
        )
        XCTAssertNil(VirtualDisplayCreateStatus.ok(1).failureReason)
        XCTAssertNil(VirtualDisplayCreateStatus.busy.failureReason)
    }
}
