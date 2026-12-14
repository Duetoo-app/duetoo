import XCTest
@testable import DuetooCore

final class QrPairingPayloadExtraTests: XCTestCase {
    private let hostId = Data(hexLiteral: "1112131415161718191a1b1c1d1e1f20")!
    private let fp = Data(hexLiteral: "b238a9498841928c8bcaf247f171809b")!
    private let qid = Data(hexLiteral: "aaaaaaaaaaaaaaaa")!
    private let token = Data(hexLiteral: "0123456789abcdef0123456789abcdef")!

    func test_buildUriRoundTripIpv4() {
        let uri = QrPairingPayload.buildURI(
            address: "192.168.1.5",
            port: 7100,
            hostId: hostId,
            fingerprint: fp,
            qid: qid,
            token: token,
            ttlSec: 90
        )
        switch QrPairingPayload.parse(uri) {
        case .success(let payload):
            XCTAssertEqual(payload.address, "192.168.1.5")
            XCTAssertEqual(payload.port, 7100)
            XCTAssertEqual(payload.hostId, hostId)
            XCTAssertEqual(payload.fingerprint, fp)
            XCTAssertEqual(payload.qid, qid)
            XCTAssertEqual(payload.token, token)
            XCTAssertEqual(payload.ttlSec, 90)
        case .failure(let err):
            XCTFail("parse failed: \(err)")
        }
    }

    func test_buildUriWrapsIpv6() {
        let uri = QrPairingPayload.buildURI(
            address: "2001:db8::1",
            hostId: hostId,
            fingerprint: fp,
            qid: qid,
            token: token
        )
        XCTAssertTrue(uri.contains("a=[2001:db8::1]"))
        switch QrPairingPayload.parse(uri) {
        case .success(let payload):
            XCTAssertEqual(payload.address, "2001:db8::1")
        case .failure(let err):
            XCTFail("\(err)")
        }
    }

    func test_missingFields() {
        XCTAssertEqual(
            QrPairingPayload.parse("duetoo://pair"),
            .failure(.missingOrInvalidField("query"))
        )
        XCTAssertEqual(
            QrPairingPayload.parse("duetoo://pair?a=1.2.3.4"),
            .failure(.missingOrInvalidField("v"))
        )
        let noAddress =
            "duetoo://pair?v=2&p=7100&id=\(hostId.hex)&fp=\(fp.hex)"
            + "&qid=\(qid.hex)&t=ASNFZ4mrze8BI0VniavN7w&e=90"
        XCTAssertEqual(
            QrPairingPayload.parse(noAddress),
            .failure(.missingOrInvalidField("a"))
        )
        let badPort =
            "duetoo://pair?v=2&a=1.2.3.4&p=99999&id=\(hostId.hex)&fp=\(fp.hex)"
            + "&qid=\(qid.hex)&t=ASNFZ4mrze8BI0VniavN7w&e=90"
        XCTAssertEqual(
            QrPairingPayload.parse(badPort),
            .failure(.missingOrInvalidField("p"))
        )
        let badId =
            "duetoo://pair?v=2&a=1.2.3.4&p=7100&id=aa&fp=\(fp.hex)"
            + "&qid=\(qid.hex)&t=ASNFZ4mrze8BI0VniavN7w&e=90"
        XCTAssertEqual(
            QrPairingPayload.parse(badId),
            .failure(.missingOrInvalidField("id"))
        )
        let badFp =
            "duetoo://pair?v=2&a=1.2.3.4&p=7100&id=\(hostId.hex)&fp=zz"
            + "&qid=\(qid.hex)&t=ASNFZ4mrze8BI0VniavN7w&e=90"
        XCTAssertEqual(
            QrPairingPayload.parse(badFp),
            .failure(.missingOrInvalidField("fp"))
        )
        let badQid =
            "duetoo://pair?v=2&a=1.2.3.4&p=7100&id=\(hostId.hex)&fp=\(fp.hex)"
            + "&qid=aa&t=ASNFZ4mrze8BI0VniavN7w&e=90"
        XCTAssertEqual(
            QrPairingPayload.parse(badQid),
            .failure(.missingOrInvalidField("qid"))
        )
    }

    func test_defaultTtlWhenMissingE() {
        let uri =
            "duetoo://pair?v=2&a=10.0.0.1&p=7100&id=\(hostId.hex)&fp=\(fp.hex)"
            + "&qid=\(qid.hex)&t=ASNFZ4mrze8BI0VniavN7w"
        switch QrPairingPayload.parse(uri) {
        case .success(let payload):
            XCTAssertEqual(payload.ttlSec, 90)
        case .failure(let err):
            XCTFail("\(err)")
        }
    }
}

private extension Data {
    init?(hexLiteral: String) {
        let cleaned = hexLiteral
        guard cleaned.count % 2 == 0, !cleaned.isEmpty else { return nil }
        var data = Data(capacity: cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else {
                return nil
            }
            data.append(byte)
            index = next
        }
        self = data
    }

    var hex: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
