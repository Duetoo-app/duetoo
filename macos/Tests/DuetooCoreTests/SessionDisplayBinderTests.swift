import XCTest
@testable import DuetooCore

final class SessionDisplayBinderTests: XCTestCase {
    private let phoneId = Data([0x01])
    private let padId = Data([0x02])
    private let phonePlan = DisplayPlan.matching(widthPx: 1080, heightPx: 2400)
    private let padPlan = DisplayPlan.matching(widthPx: 2800, heightPx: 1752)

    func test_mirrorJoinsPrimarySource() {
        var binder = SessionDisplayBinder()
        let result = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        XCTAssertEqual(result.binding?.sourceId, .primaryMirror)
        XCTAssertEqual(result.binding?.mode, .mirror)
        XCTAssertTrue(result.effects.contains(.acquireSource(.primaryMirror, plan: phonePlan)))
        XCTAssertEqual(binder.extendCount, 0)
        XCTAssertEqual(binder.readyReceiverCount, 1)
    }

    func test_extendAllocatesUniqueSourceSizedToDevice() {
        var binder = SessionDisplayBinder()
        let result = binder.bind(
            deviceId: padId,
            mode: .extend,
            plan: padPlan,
            canReceiveVideo: true
        )
        let expected = DisplaySourceID.extend(deviceId: padId)
        XCTAssertEqual(result.binding?.sourceId, expected)
        XCTAssertEqual(result.binding?.plan, padPlan)
        XCTAssertTrue(result.effects.contains(.acquireSource(expected, plan: padPlan)))
        XCTAssertEqual(binder.extendCount, 1)
    }

    func test_secondMirrorSharesPrimary_coveringUpgradeEffect() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        let join = binder.bind(
            deviceId: padId,
            mode: .mirror,
            plan: padPlan,
            canReceiveVideo: true
        )
        XCTAssertEqual(join.binding?.sourceId, .primaryMirror)
        XCTAssertTrue(
            join.effects.contains(
                .upgradeSource(.primaryMirror, plan: padPlan)
            )
        )
        XCTAssertTrue(
            join.effects.contains(.requestKeyframe(.primaryMirror))
        )
        XCTAssertEqual(binder.extendCount, 0)
        XCTAssertEqual(binder.readyReceiverCount, 2)
    }

    func test_switchMirrorToExtendReleasesPrimaryWhenLast() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        let switched = binder.setMode(
            deviceId: phoneId,
            to: .extend,
            plan: phonePlan
        )
        XCTAssertTrue(switched.accepted)
        let extendId = DisplaySourceID.extend(deviceId: phoneId)
        XCTAssertTrue(switched.effects.contains(.releaseSource(.primaryMirror)))
        XCTAssertTrue(
            switched.effects.contains(.acquireSource(extendId, plan: phonePlan))
        )
        XCTAssertEqual(binder.extendCount, 1)
    }

    func test_switchExtendToMirrorJoinsPrimaryAndReleasesExtend() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: padId,
            mode: .extend,
            plan: padPlan,
            canReceiveVideo: true
        )
        let switched = binder.setMode(
            deviceId: padId,
            to: .mirror,
            plan: padPlan
        )
        let extendId = DisplaySourceID.extend(deviceId: padId)
        XCTAssertTrue(switched.effects.contains(.releaseSource(extendId)))
        XCTAssertTrue(
            switched.effects.contains(.acquireSource(.primaryMirror, plan: padPlan))
        )
        XCTAssertEqual(binder.extendCount, 0)
    }

    func test_refuseExtendAtCap_keepsPriorMode() {
        var binder = SessionDisplayBinder()
        for i in 0..<3 {
            _ = binder.bind(
                deviceId: Data([UInt8(i + 10)]),
                mode: .extend,
                plan: padPlan,
                canReceiveVideo: true
            )
        }
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        let refused = binder.setMode(
            deviceId: phoneId,
            to: .extend,
            plan: phonePlan
        )
        XCTAssertFalse(refused.accepted)
        XCTAssertEqual(refused.refusalReason, DisplayModePolicy.extendCapReason)
        XCTAssertEqual(binder.binding(for: phoneId)?.mode, .mirror)
        XCTAssertEqual(binder.extendCount, 3)
    }

    func test_releaseLastConsumerOfSourceEmitsTeardown() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        _ = binder.bind(
            deviceId: padId,
            mode: .extend,
            plan: padPlan,
            canReceiveVideo: true
        )
        let released = binder.release(deviceId: padId)
        let extendId = DisplaySourceID.extend(deviceId: padId)
        XCTAssertTrue(released.effects.contains(.releaseSource(extendId)))
        XCTAssertFalse(released.effects.contains(.releaseSource(.primaryMirror)))
        XCTAssertEqual(binder.extendCount, 0)
        XCTAssertEqual(binder.readyReceiverCount, 1)
    }

    func test_lastOverallReceiverReleaseEmitsStopStreaming() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        let released = binder.release(deviceId: phoneId)
        XCTAssertTrue(released.effects.contains(.releaseSource(.primaryMirror)))
        XCTAssertTrue(released.effects.contains(.stopStreamingIfIdle))
        XCTAssertEqual(binder.readyReceiverCount, 0)
    }

    func test_refuseFifthReadyReceiver() {
        var binder = SessionDisplayBinder()
        for i in 0..<4 {
            let r = binder.bind(
                deviceId: Data([UInt8(i)]),
                mode: .mirror,
                plan: phonePlan,
                canReceiveVideo: true
            )
            XCTAssertNotNil(r.binding)
        }
        let fifth = binder.bind(
            deviceId: Data([0x99]),
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        XCTAssertNil(fifth.binding)
        XCTAssertEqual(
            fifth.refusalReason,
            DisplayModePolicy.readyReceiverCapReason
        )
        XCTAssertEqual(binder.readyReceiverCount, 4)
    }

    func test_extendPlanIgnoredInMirrorCovering() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        _ = binder.bind(
            deviceId: padId,
            mode: .extend,
            plan: padPlan,
            canReceiveVideo: true
        )
        XCTAssertEqual(binder.mirrorCoveringPlan(), phonePlan)
    }

    func test_setModeSameModeNoOp_andUnknownDevice() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        let same = binder.setMode(deviceId: phoneId, to: .mirror, plan: phonePlan)
        XCTAssertTrue(same.accepted)
        XCTAssertTrue(same.effects.isEmpty)
        let missing = binder.setMode(deviceId: Data([0xFF]), to: .extend, plan: phonePlan)
        XCTAssertFalse(missing.accepted)
        XCTAssertEqual(binder.release(deviceId: Data([0xFE])).effects, [])
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: false
        )
        XCTAssertEqual(binder.allBindings().count, 1)
    }

    func test_bindExtendRefusedAtCap() {
        var binder = SessionDisplayBinder()
        for i in 0..<3 {
            _ = binder.bind(
                deviceId: Data([UInt8(i + 20)]),
                mode: .extend,
                plan: padPlan,
                canReceiveVideo: true
            )
        }
        let refused = binder.bind(
            deviceId: phoneId,
            mode: .extend,
            plan: phonePlan,
            canReceiveVideo: true
        )
        XCTAssertNil(refused.binding)
        XCTAssertEqual(refused.refusalReason, DisplayModePolicy.extendCapReason)
    }

    /// Auto-start + onReceiverReady both call bind; must not tear down the panel.
    func test_rebindSameMirrorDevice_isIdempotent_noReleaseAcquire() {
        var binder = SessionDisplayBinder()
        let first = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        XCTAssertTrue(
            first.effects.contains(.acquireSource(.primaryMirror, plan: phonePlan))
        )
        let second = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        XCTAssertNotNil(second.binding)
        XCTAssertFalse(second.effects.contains(.releaseSource(.primaryMirror)))
        XCTAssertFalse(
            second.effects.contains(
                where: {
                    if case .acquireSource(.primaryMirror, _) = $0 { return true }
                    return false
                }
            )
        )
        XCTAssertTrue(second.effects.contains(.requestKeyframe(.primaryMirror)))
        XCTAssertEqual(binder.readyReceiverCount, 1)
    }

    func test_rebindSameExtendDevice_isIdempotent_noReleaseAcquire() {
        var binder = SessionDisplayBinder()
        let extendId = DisplaySourceID.extend(deviceId: padId)
        _ = binder.bind(
            deviceId: padId,
            mode: .extend,
            plan: padPlan,
            canReceiveVideo: true
        )
        let second = binder.bind(
            deviceId: padId,
            mode: .extend,
            plan: padPlan,
            canReceiveVideo: true
        )
        XCTAssertFalse(second.effects.contains(.releaseSource(extendId)))
        XCTAssertFalse(
            second.effects.contains(
                where: {
                    if case .acquireSource(extendId, _) = $0 { return true }
                    return false
                }
            )
        )
        XCTAssertTrue(second.effects.contains(.requestKeyframe(extendId)))
        XCTAssertEqual(binder.extendCount, 1)
    }

    func test_rebindSameMirrorWithLargerPlan_upgradesWithoutRelease() {
        var binder = SessionDisplayBinder()
        _ = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: phonePlan,
            canReceiveVideo: true
        )
        // Simulate hello refresh with a larger covering plan on the same device.
        let larger = padPlan
        let second = binder.bind(
            deviceId: phoneId,
            mode: .mirror,
            plan: larger,
            canReceiveVideo: true
        )
        XCTAssertFalse(second.effects.contains(.releaseSource(.primaryMirror)))
        XCTAssertTrue(
            second.effects.contains(.upgradeSource(.primaryMirror, plan: larger))
        )
        XCTAssertEqual(binder.binding(for: phoneId)?.plan, larger)
    }
}
