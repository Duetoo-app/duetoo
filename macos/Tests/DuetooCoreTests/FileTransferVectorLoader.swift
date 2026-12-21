import Foundation
import DuetooCore

/// Loads `protocol/fixtures/file-transfer-v1.json` (Spec 021).
struct FileTransferVectors {
    let root: [String: Any]

    static func load() throws -> FileTransferVectors {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(
                "protocol/fixtures/file-transfer-v1.json"
            )
            if FileManager.default.fileExists(atPath: candidate.path) {
                let data = try Data(contentsOf: candidate)
                let json = try JSONSerialization.jsonObject(with: data)
                return FileTransferVectors(root: json as? [String: Any] ?? [:])
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        throw NSError(
            domain: "FileTransferVectors",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey: "file-transfer-v1.json not found"
            ]
        )
    }

    var messages: [String: Any] {
        root["messages"] as? [String: Any] ?? [:]
    }

    var sanitizer: [[String: Any]] {
        root["sanitizer"] as? [[String: Any]] ?? []
    }

    var risk: [[String: Any]] {
        root["risk"] as? [[String: Any]] ?? []
    }

    var params: [String: Any] {
        root["params"] as? [String: Any] ?? [:]
    }

    var limits: [String: Any] {
        root["limits"] as? [String: Any] ?? [:]
    }

    var transfer: [String: Any] {
        root["transfer"] as? [String: Any] ?? [:]
    }

    var codes: [String: Any] {
        root["codes"] as? [String: Any] ?? [:]
    }
}
