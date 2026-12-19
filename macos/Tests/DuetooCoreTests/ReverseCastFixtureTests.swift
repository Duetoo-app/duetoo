import XCTest
@testable import DuetooCore

/// T-24-17: shared reverse-cast-v1.json messages.
final class ReverseCastFixtureTests: XCTestCase {
    func test_fixtureMessagesDecode() throws {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        var url: URL?
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(
                "protocol/fixtures/reverse-cast-v1.json"
            )
            if FileManager.default.fileExists(atPath: candidate.path) {
                url = candidate
                break
            }
            dir = dir.deletingLastPathComponent()
        }
        let path = try XCTUnwrap(url)
        let data = try Data(contentsOf: path)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let rows = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let name = row["name"] as? String ?? "?"
            let hex = row["hex"] as? String ?? ""
            let bytes = Data(hexString: hex)
            guard case .message(let message) = ControlMessage.decode(bytes)
            else {
                return XCTFail("decode \(name)")
            }
            XCTAssertEqual(message.capabilityId, 0x0030, name)
            XCTAssertEqual(
                Int(message.messageType),
                row["messageType"] as? Int ?? -1,
                name
            )
            if name == "cast-stats-on-cast-stream" {
                XCTAssertTrue(message.flags.isEmpty, name)
                XCTAssertEqual(message.streamId, 1, "FR-024-34")
            }
        }
    }
}

private extension Data {
    init(hexString: String) {
        var data = Data()
        var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2)
            if let byte = UInt8(hexString[index..<next], radix: 16) {
                data.append(byte)
            }
            index = next
        }
        self = data
    }
}
