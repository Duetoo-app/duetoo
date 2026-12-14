import XCTest
@testable import DuetooCore

final class DisplayModeNotifyTests: XCTestCase {
    func test_fixtureVectors_byteExact() throws {
        let vectors = try DisplayModeVectorLoader.load()
        XCTAssertEqual(vectors.types.DISPLAY_MODE, 0x0C)
        XCTAssertEqual(vectors.modes.mirror, 0)
        XCTAssertEqual(vectors.modes.extend, 1)

        let mirrorPayload = try XCTUnwrap(
            AuthFrames.DisplayModeNotify(mode: .mirror).encode()
        )
        XCTAssertEqual(mirrorPayload.hexString, vectors.payloads.DISPLAY_MODE_MIRROR)

        let extendPayload = try XCTUnwrap(
            AuthFrames.DisplayModeNotify(mode: .extend).encode()
        )
        XCTAssertEqual(extendPayload.hexString, vectors.payloads.DISPLAY_MODE_EXTEND)

        let mirrorFrame = AuthFrames.encode(
            AuthFrames.Frame(type: .displayMode, payload: mirrorPayload)
        )
        XCTAssertEqual(mirrorFrame.hexString, vectors.frames.DISPLAY_MODE_MIRROR)

        let extendFrame = AuthFrames.encode(
            AuthFrames.Frame(type: .displayMode, payload: extendPayload)
        )
        XCTAssertEqual(extendFrame.hexString, vectors.frames.DISPLAY_MODE_EXTEND)
    }

    func test_decodeUnknownSubtypeStillRejectsUnknown_notDisplayMode() {
        // 0x05 is unused (0x0D is Spec 015 CRYPTO_ON) — reject unknown subtypes.
        var data = Data()
        data.append(contentsOf: [0x44, 0x41, 0x55, 0x54, 0x05, 0x00, 0x01, 0x00])
        if case .frame = AuthFrames.decode(data) {
            XCTFail("unknown subtype must not decode as a frame")
        }
    }

    func test_herrTooManyReceiversCode() {
        XCTAssertEqual(AuthFrames.HerrCode.tooManyReceivers.rawValue, 0x000C)
    }

    func test_displayModeNotifyDecodeRejectsBadPayload() {
        XCTAssertNil(AuthFrames.DisplayModeNotify.decode(Data()))
        XCTAssertNil(AuthFrames.DisplayModeNotify.decode(Data([0x02])))
        XCTAssertEqual(
            AuthFrames.encodeDisplayMode(.mirror).hexString,
            "444155540c000100"
        )
    }
}

private struct DisplayModeVectors: Decodable {
    struct Types: Decodable { var DISPLAY_MODE: Int }
    struct Modes: Decodable { var mirror: Int; var extend: Int }
    struct Payloads: Decodable {
        var DISPLAY_MODE_MIRROR: String
        var DISPLAY_MODE_EXTEND: String
    }
    struct Frames: Decodable {
        var DISPLAY_MODE_MIRROR: String
        var DISPLAY_MODE_EXTEND: String
    }
    var types: Types
    var modes: Modes
    var payloads: Payloads
    var frames: Frames
}

private enum DisplayModeVectorLoader {
    static func load() throws -> DisplayModeVectors {
        var dir = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 {
            dir = dir.deletingLastPathComponent()
            let candidate = dir
                .appendingPathComponent("protocol/fixtures/display-mode-v1.json")
            if FileManager.default.fileExists(atPath: candidate.path) {
                let data = try Data(contentsOf: candidate)
                return try JSONDecoder().decode(DisplayModeVectors.self, from: data)
            }
        }
        throw NSError(
            domain: "DisplayModeVectorLoader",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "display-mode-v1.json not found from \(#filePath)"
            ]
        )
    }
}

private extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
