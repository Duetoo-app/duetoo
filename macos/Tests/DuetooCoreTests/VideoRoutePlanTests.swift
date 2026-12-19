import XCTest
@testable import DuetooCore

final class VideoRoutePlanTests: XCTestCase {
    private let phoneId = Data([0x01])
    private let padId = Data([0x02])
    private let guestId = Data([0x03])
    private let plan = DisplayPlan.fallback

    func test_mirrorFanOut_onlyMirrorReadySessions() {
        let bindings = [
            SessionDisplayBinding(
                deviceId: phoneId,
                mode: .mirror,
                sourceId: .primaryMirror,
                plan: plan,
                canReceiveVideo: true
            ),
            SessionDisplayBinding(
                deviceId: padId,
                mode: .extend,
                sourceId: .extend(deviceId: padId),
                plan: plan,
                canReceiveVideo: true
            ),
            SessionDisplayBinding(
                deviceId: guestId,
                mode: .mirror,
                sourceId: .primaryMirror,
                plan: plan,
                canReceiveVideo: false
            ),
        ]
        let keys = VideoRoutePlan.sessionDeviceIds(
            for: .primaryMirror,
            bindings: bindings
        )
        XCTAssertEqual(keys, [phoneId])
    }

    func test_extendUnicast_onlyThatDevice() {
        let extendId = DisplaySourceID.extend(deviceId: padId)
        let bindings = [
            SessionDisplayBinding(
                deviceId: phoneId,
                mode: .mirror,
                sourceId: .primaryMirror,
                plan: plan,
                canReceiveVideo: true
            ),
            SessionDisplayBinding(
                deviceId: padId,
                mode: .extend,
                sourceId: extendId,
                plan: plan,
                canReceiveVideo: true
            ),
        ]
        let keys = VideoRoutePlan.sessionDeviceIds(
            for: extendId,
            bindings: bindings
        )
        XCTAssertEqual(keys, [padId])
    }
}
