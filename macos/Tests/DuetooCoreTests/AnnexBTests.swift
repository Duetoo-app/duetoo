import XCTest
@testable import DuetooCore

/// T-24-04: Annex-B splitting and length-prefix conversion.
final class AnnexBTests: XCTestCase {
    func test_mixedStartCodesAndTrailingZeros() {
        // 4-byte SPS, 3-byte PPS, trailing zeros inside the AU after PPS.
        var annexB = Data([0, 0, 0, 1, 0x67, 0x42, 0x00, 0x1E])
        annexB.append(contentsOf: [0, 0, 1, 0x68, 0xCE, 0x06, 0xE2, 0, 0])
        annexB.append(contentsOf: [0, 0, 0, 1, 0x65, 0x88, 0x84, 0x01, 0, 0])
        let nals = AnnexB.splitNals(annexB)
        XCTAssertEqual(nals.count, 3)
        XCTAssertEqual(nals[0], Data([0x67, 0x42, 0x00, 0x1E]))
        XCTAssertEqual(nals[1], Data([0x68, 0xCE, 0x06, 0xE2]))
        // Trailing zeros after the last NAL are stripped.
        XCTAssertEqual(nals[2], Data([0x65, 0x88, 0x84, 0x01]))
    }

    func test_avcParameterSetsStrippedAndLengthPrefixed() throws {
        var annexB = Data([0, 0, 0, 1, 0x67, 0x42])
        annexB.append(contentsOf: [0, 0, 0, 1, 0x68, 0xCE])
        annexB.append(contentsOf: [0, 0, 0, 1, 0x65, 0x88, 0x01])
        let sample = try XCTUnwrap(AnnexB.prepareSample(annexB, codec: .avc))
        XCTAssertEqual(sample.parameterSets?.sps, Data([0x67, 0x42]))
        XCTAssertEqual(sample.parameterSets?.pps, Data([0x68, 0xCE]))
        XCTAssertNil(sample.parameterSets?.vps)
        // One IDR NAL, length-prefixed.
        XCTAssertEqual(
            sample.lengthPrefixedNals,
            Data([0, 0, 0, 3, 0x65, 0x88, 0x01])
        )
    }

    func test_hevcRequiresVps() throws {
        var withoutVps = Data([0, 0, 0, 1, 0x42, 0x01]) // SPS type 33
        withoutVps.append(contentsOf: [0, 0, 0, 1, 0x44, 0x01]) // PPS 34
        withoutVps.append(contentsOf: [0, 0, 0, 1, 0x26, 0x01]) // IDR
        XCTAssertNil(AnnexB.prepareSample(withoutVps, codec: .hevc))

        var withVps = Data([0, 0, 0, 1, 0x40, 0x01]) // VPS 32
        withVps.append(withoutVps)
        let sample = try XCTUnwrap(AnnexB.prepareSample(withVps, codec: .hevc))
        XCTAssertNotNil(sample.parameterSets?.vps)
        XCTAssertEqual(
            sample.lengthPrefixedNals,
            Data([0, 0, 0, 2, 0x26, 0x01])
        )
    }

    func test_emptyAndMalformed() throws {
        XCTAssertEqual(AnnexB.splitNals(Data()), [])
        XCTAssertEqual(AnnexB.splitNals(Data([0, 0, 1])), [])
        XCTAssertNil(AnnexB.prepareSample(Data(), codec: .avc))
        // P-frame without parameter sets still yields sample NALs.
        let p = Data([0, 0, 0, 1, 0x41, 0x9A])
        let sample = try XCTUnwrap(AnnexB.prepareSample(p, codec: .avc))
        XCTAssertNil(sample.parameterSets)
        XCTAssertEqual(sample.lengthPrefixedNals, Data([0, 0, 0, 2, 0x41, 0x9A]))
    }

    func test_fixtureSamplesWhenPresent() throws {
        let url = fixtureURL("cast-annexb-v1.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("cast-annexb-v1.json not yet generated")
        }
        let data = try Data(contentsOf: url)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let samples = try XCTUnwrap(json["samples"] as? [[String: Any]])
        XCTAssertFalse(samples.isEmpty)
        for row in samples {
            let name = row["name"] as? String ?? "?"
            let codecName = row["codec"] as? String ?? "avc"
            let codec: ReverseCastCodec = codecName == "hevc" ? .hevc : .avc
            let annexB = try XCTUnwrap(
                Data(base64Encoded: row["annexBBase64"] as? String ?? "")
            )
            let sample = try XCTUnwrap(
                AnnexB.prepareSample(annexB, codec: codec),
                name
            )
            if row["expectParameterSets"] as? Bool == true {
                XCTAssertNotNil(sample.parameterSets, name)
            }
            XCTAssertFalse(sample.lengthPrefixedNals.isEmpty, name)
        }
    }

    private func fixtureURL(_ name: String) -> URL {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("protocol/fixtures/\(name)")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
            dir = dir.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: "/tmp/\(name)")
    }
}
