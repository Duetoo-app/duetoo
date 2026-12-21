import XCTest
@testable import DuetooCore

/// T-24-15
final class VideoRoutePlanSuspendTests: XCTestCase {
    func test_suspendedSessionExcludedBindingUntouched() {
        let deviceA = Data([0xAA])
        let deviceB = Data([0xBB])
        let bindings = [
            SessionDisplayBinding(
                deviceId: deviceA,
                mode: .mirror,
                sourceId: .primaryMirror,
                plan: .fallback,
                canReceiveVideo: true
            ),
            SessionDisplayBinding(
                deviceId: deviceB,
                mode: .extend,
                sourceId: .extend(deviceId: deviceB),
                plan: .fallback,
                canReceiveVideo: true
            )
        ]
        var suspended = Set<Data>()
        _ = VideoRoutePlan.withSuspend(
            deviceId: deviceA,
            suspended: true,
            into: &suspended
        )
        let routed = VideoRoutePlan.sessionDeviceIds(
            for: .primaryMirror,
            bindings: bindings,
            suspendedDeviceIds: suspended
        )
        XCTAssertEqual(routed, [])
        let extend = VideoRoutePlan.sessionDeviceIds(
            for: .extend(deviceId: deviceB),
            bindings: bindings,
            suspendedDeviceIds: suspended
        )
        XCTAssertEqual(extend, [deviceB])
        XCTAssertTrue(bindings[0].canReceiveVideo)
        _ = VideoRoutePlan.withSuspend(
            deviceId: deviceA,
            suspended: false,
            into: &suspended
        )
        let resumed = VideoRoutePlan.sessionDeviceIds(
            for: .primaryMirror,
            bindings: bindings,
            suspendedDeviceIds: suspended
        )
        XCTAssertEqual(resumed, [deviceA])
    }
}
