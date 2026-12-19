import XCTest
@testable import DuetooCore

final class TrustChangeLogObserverTests: XCTestCase {
    private let device = Data([0xAB, 0xCD, 0xEF, 0x01, 0x23, 0x45, 0x67, 0x89, 0x00])

    func test_forgottenLineTruncatesTheDeviceId() {
        XCTAssertEqual(
            TrustChangeLogObserver.line(for: .forgotten(deviceId: device)),
            "trust: forgotten device=abcdef01"
        )
    }

    func test_permissionLineNamesBothSides() {
        XCTAssertEqual(
            TrustChangeLogObserver.line(for: .permissionChanged(
                deviceId: device,
                from: .viewOnly,
                to: .control
            )),
            "trust: permission device=abcdef01 from=viewOnly to=control"
        )
        XCTAssertEqual(
            TrustChangeLogObserver.line(for: .permissionChanged(
                deviceId: device,
                from: .control,
                to: .viewOnly
            )),
            "trust: permission device=abcdef01 from=control to=viewOnly"
        )
    }

    func test_autoConnectLine() {
        XCTAssertEqual(
            TrustChangeLogObserver.line(
                for: .autoConnectChanged(deviceId: device, enabled: true)
            ),
            "trust: autoconnect device=abcdef01 enabled=true"
        )
    }

    func test_observerWritesThroughItsSink() {
        var lines: [String] = []
        let observer = TrustChangeLogObserver { lines.append($0) }

        observer.trustDidChange(.forgotten(deviceId: device))

        XCTAssertEqual(lines, ["trust: forgotten device=abcdef01"])
    }

    func test_shortDeviceIdIsNotPadded() {
        XCTAssertEqual(
            TrustChangeLogObserver.line(
                for: .forgotten(deviceId: Data([0x0A, 0x0B]))
            ),
            "trust: forgotten device=0a0b"
        )
    }
}
