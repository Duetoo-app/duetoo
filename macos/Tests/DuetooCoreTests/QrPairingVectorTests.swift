import XCTest
@testable import DuetooCore
import DuetooCrypto

final class QrPairingVectorTests: XCTestCase {
    private var crypto: CryptoKitPairingProvider!
    private var fixture: [String: Any]!

    override func setUpWithError() throws {
        crypto = CryptoKitPairingProvider()
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("protocol/fixtures/pairing-v2-qr.json")
        let data = try Data(contentsOf: url)
        fixture = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    func test_qrKeyProofFpMatchFixture() throws {
        let keys = try XCTUnwrap(fixture["keys"] as? [String: String])
        let qr = try XCTUnwrap(fixture["qr"] as? [String: Any])
        let derived = try XCTUnwrap(fixture["derived"] as? [String: String])

        let qrKey = PairingCrypto.qrKey(
            crypto: crypto,
            qrToken: Data(hex: qr["qrToken"] as! String),
            nonceC: Data(hex: keys["nonceC"]!),
            nonceH: Data(hex: keys["nonceH"]!)
        )
        XCTAssertEqual(qrKey.hexString, derived["qrKey"])

        let proof = PairingCrypto.qrProof(
            crypto: crypto,
            qrKey: qrKey,
            transcript: Data(hex: keys["transcript"]!),
            qid: Data(hex: qr["qid"] as! String),
            deviceId: Data(hex: keys["deviceId"]!)
        )
        XCTAssertEqual(proof.hexString, derived["proof"])

        let fp = PairingCrypto.hostFingerprint(
            crypto: crypto,
            hostPub: Data(hex: keys["hostPub"]!)
        )
        XCTAssertEqual(fp.hexString, derived["fp"])
    }

    func test_qrProofFrameBytesMatchFixture() throws {
        let frames = try XCTUnwrap(fixture["frames"] as? [String: String])
        let payloads = try XCTUnwrap(fixture["payloads"] as? [String: String])
        let qr = try XCTUnwrap(fixture["qr"] as? [String: Any])
        let derived = try XCTUnwrap(fixture["derived"] as? [String: String])

        let payload = AuthFrames.QrProof(
            qid: Data(hex: qr["qid"] as! String),
            proof: Data(hex: derived["proof"]!)
        ).encode()!
        XCTAssertEqual(payload.hexString, payloads["QR_PROOF"])

        let frame = AuthFrames.encode(
            AuthFrames.Frame(type: .qrProof, payload: payload)
        )
        XCTAssertEqual(frame.hexString, frames["QR_PROOF"])
    }

    func test_uriParseRoundTrip() throws {
        let uri = try XCTUnwrap(fixture["uri"] as? [String: String])
        let parse = try XCTUnwrap(fixture["parse"] as? [String: Any])
        let expected = try XCTUnwrap(parse["ipv4"] as? [String: Any])

        switch QrPairingPayload.parse(uri["ipv4"]!) {
        case .success(let payload):
            XCTAssertEqual(payload.version, expected["version"] as? Int)
            XCTAssertEqual(payload.address, expected["address"] as? String)
            XCTAssertEqual(payload.port, expected["port"] as? Int)
            XCTAssertEqual(payload.hostId.hexString, expected["hostId"] as? String)
            XCTAssertEqual(payload.fingerprint.hexString, expected["fp"] as? String)
            XCTAssertEqual(payload.qid.hexString, expected["qid"] as? String)
            XCTAssertEqual(payload.token.hexString, expected["token"] as? String)
        case .failure(let err):
            XCTFail("parse failed: \(err)")
        }

        switch QrPairingPayload.parse(uri["ipv6"]!) {
        case .success(let payload):
            XCTAssertEqual(payload.address, "2001:db8::1")
        case .failure(let err):
            XCTFail("ipv6 parse failed: \(err)")
        }
    }

    func test_uriErrorCases() throws {
        let errors = try XCTUnwrap(fixture["errors"] as? [String: String])
        XCTAssertEqual(
            QrPairingPayload.parse(errors["wrongVersion"]!),
            .failure(.unsupportedVersion)
        )
        XCTAssertEqual(
            QrPairingPayload.parse(errors["missingToken"]!),
            .failure(.missingOrInvalidField("t"))
        )
        XCTAssertEqual(
            QrPairingPayload.parse(errors["notPairScheme"]!),
            .failure(.notDuetooPair)
        )
    }
}

private extension Data {
    init(hex: String) {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            data.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        self = data
    }

    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
