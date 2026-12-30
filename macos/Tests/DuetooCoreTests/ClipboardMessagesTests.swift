import XCTest
@testable import DuetooCore

final class ClipboardMessagesTests: XCTestCase {
    private var vectors: [[String: Any]] = []
    private var root: [String: Any] = [:]

    override func setUpWithError() throws {
        root = try loadClipboardFixture()
        vectors = root["messages"] as? [[String: Any]] ?? []
    }

    func test_stateRoundTripAndReservedBits() throws {
        for row in vectors where row.str("type") == "CLIP_STATE" {
            let body = row.hex("bodyHex")
            let bits = try XCTUnwrap(ClipboardMessages.decodeState(body))
            XCTAssertEqual(bits.contains(.sending), row.bool("sending"), row.str("name"))
            XCTAssertEqual(bits.contains(.accepting), row.bool("accepting"), row.str("name"))
            let encoded = ClipboardMessages.encodeState(bits)
            if let expected = row["encodeBodyHex"] as? String {
                XCTAssertEqual(encoded, expected.hexData, row.str("name"))
            } else if row.str("name") != "clip-state-reserved-bits-ignored" {
                XCTAssertEqual(encoded, body, row.str("name"))
            }
        }
        XCTAssertNil(ClipboardMessages.decodeState(Data()))
        XCTAssertNil(ClipboardMessages.decodeState(Data([1, 2])))
    }

    func test_textRoundTripHiAndFlags() throws {
        let row = try XCTUnwrap(vectors.first { $0.str("name") == "clip-text-hi" })
        let decoded = try XCTUnwrap(ClipboardMessages.decodeText(row.hex("bodyHex")))
        XCTAssertEqual(decoded.clipId, 0x0102_0304_0506_0708)
        XCTAssertEqual(decoded.flags, 0)
        XCTAssertEqual(decoded.text, Data("hi".utf8))
        XCTAssertEqual(
            ClipboardMessages.encodeText(
                clipId: decoded.clipId,
                flags: 0,
                text: decoded.text
            ),
            row.hex("bodyHex")
        )
    }

    func test_textSensitiveBitAndCrlfNulPreserved() throws {
        let sensitive = try XCTUnwrap(
            vectors.first { $0.str("name") == "clip-text-sensitive-bit" }
        )
        let decoded = try XCTUnwrap(ClipboardMessages.decodeText(sensitive.hex("bodyHex")))
        XCTAssertEqual(decoded.flags, 1)
        XCTAssertEqual(String(data: decoded.text, encoding: .utf8), "sec")

        let crlf = try XCTUnwrap(vectors.first { $0.str("name") == "clip-text-crlf" })
        let crlfDecoded = try XCTUnwrap(ClipboardMessages.decodeText(crlf.hex("bodyHex")))
        XCTAssertEqual(crlfDecoded.text, crlf.hex("textHex"))

        let nul = try XCTUnwrap(vectors.first { $0.str("name") == "clip-text-nul" })
        XCTAssertEqual(
            ClipboardMessages.decodeText(nul.hex("bodyHex"))?.text,
            nul.hex("textHex")
        )
    }

    func test_resultRoundTripAndBodyLength() throws {
        for row in vectors where row.str("type") == "CLIP_RESULT" {
            let decoded = try XCTUnwrap(ClipboardMessages.decodeResult(row.hex("bodyHex")))
            XCTAssertEqual(Int(decoded.result.rawValue), row.int("result"), row.str("name"))
            XCTAssertEqual(
                ClipboardMessages.encodeResult(
                    clipId: decoded.clipId,
                    result: decoded.result
                ),
                row.hex("bodyHex")
            )
        }
        XCTAssertNil(ClipboardMessages.decodeResult(Data(count: 8)))
        XCTAssertNil(ClipboardMessages.decodeResult(Data(count: 10)))
    }

    func test_streamSelectionBoundaries() {
        let bounds = root["boundaries"] as? [String: Any] ?? [:]
        XCTAssertFalse(
            ClipboardMessages.requiresStream(
                textByteCount: bounds.int("inlineMaxTextBytes")
            )
        )
        XCTAssertTrue(
            ClipboardMessages.requiresStream(
                textByteCount: bounds.int("streamMinTextBytes")
            )
        )
        let inline = Data(count: ClipboardLimits.inlineTextMaxBytes)
        let msg = ClipboardMessages.controlText(
            clipId: 1, flags: 0, text: inline, streamId: 0
        )
        XCTAssertFalse(msg.flags.contains(.flowControlled))
        let stream = ClipboardMessages.controlText(
            clipId: 1, flags: 0, text: Data(count: 4_088), streamId: 2
        )
        XCTAssertTrue(stream.flags.contains([.flowControlled, .endStream]))
    }

    func test_emptyAndTruncatedTextBodiesRejected() {
        XCTAssertNil(ClipboardMessages.decodeText(Data(count: 8)))
        var emptyText = Data()
        emptyText.appendBigEndian(UInt64(1))
        emptyText.append(0)
        let decoded = ClipboardMessages.decodeText(emptyText)
        XCTAssertEqual(decoded?.text.count, 0)
    }
}

final class ClipboardEncodingTests: XCTestCase {
    func test_noNormalizationAndInvalidUtf8() throws {
        let root = try loadClipboardFixture()
        for row in root["edgeTexts"] as? [[String: Any]] ?? [] {
            let data = row.hex("utf8Hex")
            XCTAssertNotNil(String(data: data, encoding: .utf8), row.str("name"))
            let body = ClipboardMessages.encodeText(clipId: 1, flags: 0, text: data)
            XCTAssertEqual(ClipboardMessages.decodeText(body)?.text, data)
        }
        for row in root["invalidUtf8"] as? [[String: Any]] ?? [] {
            let data = row.hex("hex")
            XCTAssertNil(String(data: data, encoding: .utf8), row.str("name"))
        }
    }

    func test_sizeMeasuredInUtf8Bytes() {
        let emoji = Data("😀".utf8)
        XCTAssertEqual(emoji.count, 4)
        XCTAssertEqual(
            ClipboardPolicy.checkText(emoji, maxTextBytes: 3),
            .tooLarge
        )
        XCTAssertNil(ClipboardPolicy.checkText(emoji, maxTextBytes: 4))
    }
}

final class ClipboardCapabilityTests: XCTestCase {
    func test_descriptorAndParamsTlv() throws {
        let root = try loadClipboardFixture()
        let cap = root["capability"] as? [String: Any] ?? [:]
        XCTAssertEqual(ClipboardParams.descriptor.id, UInt16(cap.int("id")))
        XCTAssertEqual(ClipboardParams.descriptor.maxRevision, UInt8(cap.int("maxRevision")))
        XCTAssertEqual(ClipboardParams.descriptor.roles, [.send, .receive])
        XCTAssertEqual(ClipboardParams.descriptor.params, cap.hex("paramsHex"))
        XCTAssertEqual(
            ClipboardParams.descriptor.entry.id,
            ControlCapabilityId.clipboard
        )
        // CAPS entry bytes: id ‖ rev ‖ roles ‖ paramLen ‖ params
        var entry = Data()
        entry.appendBigEndian(ControlCapabilityId.clipboard)
        entry.append(1)
        entry.append(3)
        entry.append(UInt8(ClipboardParams.descriptor.params.count))
        entry.append(ClipboardParams.descriptor.params)
        XCTAssertEqual(entry, cap.hex("capsEntryHex"))

        for row in root["paramsTlv"] as? [[String: Any]] ?? [] {
            XCTAssertEqual(
                ClipboardParams.decodeMaxTextBytes(row.hex("hex")),
                row.int("maxTextBytes"),
                row.str("name")
            )
        }
    }
}

final class ClipboardFixtureTests: XCTestCase {
    func test_fixtureLoadsAndMatchesCapabilityId() throws {
        let root = try loadClipboardFixture()
        XCTAssertEqual(root.int("version"), 1)
        let cap = root["capability"] as? [String: Any] ?? [:]
        XCTAssertEqual(cap.int("id"), Int(ControlCapabilityId.clipboard))
    }
}

func loadClipboardFixture() throws -> [String: Any] {
    var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    for _ in 0..<8 {
        let candidate = dir.appendingPathComponent(
            "protocol/fixtures/clipboard-v1.json"
        )
        if FileManager.default.fileExists(atPath: candidate.path) {
            let data = try Data(contentsOf: candidate)
            let json = try JSONSerialization.jsonObject(with: data)
            return json as? [String: Any] ?? [:]
        }
        let parent = dir.deletingLastPathComponent()
        if parent.path == dir.path { break }
        dir = parent
    }
    throw NSError(
        domain: "ClipboardFixture",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "clipboard-v1.json not found"]
    )
}
