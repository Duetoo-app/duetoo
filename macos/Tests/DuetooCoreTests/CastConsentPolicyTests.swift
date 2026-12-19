import XCTest
@testable import DuetooCore

/// T-24-13
final class CastConsentPolicyTests: XCTestCase {
    func test_matrixAndViewerLimit() {
        XCTAssertEqual(
            CastConsentPolicy.decide(
                stored: .unset, activeViewers: 0, maxViewers: 2,
                alreadyCastingThisDevice: false
            ),
            .ask
        )
        XCTAssertEqual(
            CastConsentPolicy.decide(
                stored: .allowed, activeViewers: 0, maxViewers: 2,
                alreadyCastingThisDevice: false
            ),
            .allow
        )
        XCTAssertEqual(
            CastConsentPolicy.decide(
                stored: .denied, activeViewers: 0, maxViewers: 2,
                alreadyCastingThisDevice: false
            ),
            .deny(ReverseCastReason.declinedByUser)
        )
        XCTAssertEqual(
            CastConsentPolicy.decide(
                stored: .allowed, activeViewers: 2, maxViewers: 2,
                alreadyCastingThisDevice: false
            ),
            .deny(ReverseCastReason.viewerBusy)
        )
        XCTAssertEqual(
            CastConsentPolicy.decide(
                stored: .allowed, activeViewers: 0, maxViewers: 2,
                alreadyCastingThisDevice: true
            ),
            .deny(ReverseCastReason.viewerBusy)
        )
    }

    func test_forgetClearsAndEpochMismatchIsUnset() {
        let store = InMemoryCastConsentStore()
        let device = Data([1, 2, 3])
        store.save(
            deviceId: device,
            epoch: TrustEpoch(rawValue: 10),
            consent: .allowed
        )
        XCTAssertEqual(
            store.load(deviceId: device, epoch: TrustEpoch(rawValue: 10)),
            .allowed
        )
        XCTAssertEqual(
            store.load(deviceId: device, epoch: TrustEpoch(rawValue: 11)),
            .unset
        )
        store.clear(deviceId: device)
        XCTAssertEqual(
            store.load(deviceId: device, epoch: TrustEpoch(rawValue: 10)),
            .unset
        )
    }

    func test_independentFromDevicePermission() {
        // Policy does not take DevicePermission — view-only may cast.
        let decision = CastConsentPolicy.decide(
            stored: .allowed,
            activeViewers: 0,
            maxViewers: 2,
            alreadyCastingThisDevice: false
        )
        XCTAssertEqual(decision, .allow)
        XCTAssertEqual(DevicePermission.viewOnly, .viewOnly)
    }
}
