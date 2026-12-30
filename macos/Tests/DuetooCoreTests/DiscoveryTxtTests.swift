import XCTest
@testable import DuetooCore

final class DiscoveryTxtTests: XCTestCase {
    func test_encodeContainsRequiredKeys() {
        let record = DiscoveryTxt.encode(
            displayName: "Mostafa’s MacBook",
            hostIdHex: "0123456789abcdef0123456789abcdef",
            version: 1
        )
        XCTAssertEqual(record["dn"], "Mostafa’s MacBook")
        XCTAssertEqual(record["id"], "0123456789abcdef0123456789abcdef")
        XCTAssertEqual(record["v"], "1")
    }

    func test_encodeTruncatesDisplayNameTo63Bytes() {
        let long = String(repeating: "á", count: 40) // 2 bytes each in UTF-8
        let record = DiscoveryTxt.encode(
            displayName: long,
            hostIdHex: String(repeating: "ab", count: 16),
            version: 1
        )
        let dn = record["dn"] ?? ""
        XCTAssertLessThanOrEqual(dn.utf8.count, 63)
        XCTAssertFalse(dn.isEmpty)
    }

    func test_displayNamePrefersDnThenInstanceThenEndpoint() {
        XCTAssertEqual(
            DiscoveryTxt.displayName(
                txt: ["dn": "From TXT", "v": "1"],
                instanceName: "Instance",
                endpoint: "10.0.0.1:7100"
            ),
            "From TXT"
        )
        XCTAssertEqual(
            DiscoveryTxt.displayName(
                txt: ["v": "1"],
                instanceName: "Instance",
                endpoint: "10.0.0.1:7100"
            ),
            "Instance"
        )
        XCTAssertEqual(
            DiscoveryTxt.displayName(
                txt: [:],
                instanceName: "Duetoo",
                endpoint: "10.0.0.1:7100"
            ),
            "Duetoo"
        )
        XCTAssertEqual(
            DiscoveryTxt.displayName(
                txt: [:],
                instanceName: "",
                endpoint: "10.0.0.1:7100"
            ),
            "10.0.0.1:7100"
        )
        XCTAssertEqual(
            DiscoveryTxt.displayName(
                txt: ["dn": "   "],
                instanceName: "  ",
                endpoint: "10.0.0.1:7100"
            ),
            "10.0.0.1:7100"
        )
    }

    func test_sanitizeInstanceName() {
        XCTAssertEqual(
            DiscoveryTxt.sanitizeInstanceName("Mostafa’s MacBook Pro"),
            "Mostafa’s MacBook Pro"
        )
        XCTAssertEqual(
            DiscoveryTxt.sanitizeInstanceName("  "),
            "Duetoo"
        )
        let long = String(repeating: "A", count: 80)
        let sanitized = DiscoveryTxt.sanitizeInstanceName(long)
        XCTAssertLessThanOrEqual(sanitized.utf8.count, 63)
        XCTAssertTrue(sanitized.hasPrefix("A"))
    }

    func test_hostIdHexFromFingerprint() {
        let fp = Data((0..<16).map { UInt8($0) })
        XCTAssertEqual(
            DiscoveryTxt.hostIdHex(fingerprint: fp),
            "000102030405060708090a0b0c0d0e0f"
        )
    }

    func test_waitingMenuTitleWhileWindowOpen() {
        XCTAssertEqual(
            PairingMenuTitles.pairNewDevice(remainingSeconds: 0),
            "Pair New Device…"
        )
        XCTAssertEqual(
            PairingMenuTitles.pairNewDevice(remainingSeconds: 41),
            "Waiting for new device… (0:41)"
        )
        XCTAssertEqual(
            PairingMenuTitles.pairNewDevice(remainingSeconds: 125),
            "Waiting for new device… (2:05)"
        )
    }
}
