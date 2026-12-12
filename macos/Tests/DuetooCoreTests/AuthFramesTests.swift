import XCTest
@testable import DuetooCore

final class AuthFramesTests: XCTestCase {
    func testVectorFramesRoundTrip() throws {
        let vectors = try PairingVectorLoader.load()
        let cases: [(AuthFrames.FrameType, String)] = [
            (.ident, vectors.frames.IDENT),
            (.offer, vectors.frames.OFFER),
            (.reveal, vectors.frames.REVEAL),
            (.accept, vectors.frames.ACCEPT),
            (.challenge, vectors.frames.CHALLENGE),
            (.proof, vectors.frames.PROOF),
            (.authOk, vectors.frames.AUTH_OK),
            (.permissionUpdate, vectors.frames.PERMISSION_UPDATE),
            (.sessionEnd, vectors.frames.SESSION_END),
            (.abort, vectors.frames.ABORT),
        ]
        for (type, hex) in cases {
            let data = hex.hexData
            guard case .frame(let frame, let consumed) = AuthFrames.decode(data) else {
                XCTFail("decode failed for \(type)")
                continue
            }
            XCTAssertEqual(frame.type, type)
            XCTAssertEqual(consumed, data.count)
            XCTAssertEqual(AuthFrames.encode(frame), data)
        }
    }

    func testOversizeLengthRejected() {
        var data = Data()
        var magic = AuthFrames.magic.bigEndian
        data.append(Data(bytes: &magic, count: 4))
        data.append(0x01)
        var length = UInt16(513).bigEndian
        data.append(Data(bytes: &length, count: 2))
        XCTAssertEqual(AuthFrames.decode(data), .reject)
    }

    func testTruncatedNeedsMore() {
        let partial = Data([0x44, 0x41, 0x55, 0x54, 0x01, 0x00])
        XCTAssertEqual(AuthFrames.decode(partial), .needMore)
    }

    func testUnknownTypeRejected() {
        var data = Data()
        var magic = AuthFrames.magic.bigEndian
        data.append(Data(bytes: &magic, count: 4))
        data.append(0xEE)
        var length = UInt16(0).bigEndian
        data.append(Data(bytes: &length, count: 2))
        XCTAssertEqual(AuthFrames.decode(data), .reject)
    }

    func testSplitAtEveryOffset() throws {
        let vectors = try PairingVectorLoader.load()
        let full = vectors.frames.IDENT.hexData
        for split in 0..<full.count {
            let first = AuthFrames.decode(full.prefix(split))
            if split < 7 {
                XCTAssertEqual(first, .needMore)
            }
            var buffer = Data(full.prefix(split))
            buffer.append(full.suffix(from: split))
            guard case .frame(_, let consumed) = AuthFrames.decode(buffer) else {
                XCTFail("split \(split)")
                return
            }
            XCTAssertEqual(consumed, full.count)
        }
    }

    func testIdentPayloadMatchesVector() throws {
        let vectors = try PairingVectorLoader.load()
        let ident = try XCTUnwrap(AuthFrames.Ident.decode(vectors.payloads.IDENT.hexData))
        XCTAssertEqual(ident.deviceId, vectors.ids.deviceId.hexData)
        XCTAssertEqual(ident.devicePub, vectors.keys.devicePub.hexData)
        XCTAssertEqual(ident.name, vectors.ids.name)
        XCTAssertEqual(ident.encode(), vectors.payloads.IDENT.hexData)
    }

    func testDeviceNameSanitizerStripsControls() {
        let raw = "Hi\u{202E}there\u{0001}!"
        let cleaned = DeviceNameSanitizer.sanitize(raw)
        XCTAssertFalse(cleaned.contains("\u{202E}"))
        XCTAssertEqual(cleaned, "Hithere!")
    }
}
