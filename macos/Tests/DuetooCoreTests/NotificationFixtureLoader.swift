import Foundation
import DuetooCore

/// Loads `protocol/fixtures/notifications-v1.json` (Spec 023).
struct NotificationVectors {
    let root: [String: Any]

    static func load() throws -> NotificationVectors {
        var dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(
                "protocol/fixtures/notifications-v1.json"
            )
            if FileManager.default.fileExists(atPath: candidate.path) {
                let data = try Data(contentsOf: candidate)
                let json = try JSONSerialization.jsonObject(with: data)
                return NotificationVectors(
                    root: json as? [String: Any] ?? [:]
                )
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        throw NSError(
            domain: "NotificationVectors",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey: "notifications-v1.json not found"
            ]
        )
    }

    func rows(_ key: String) -> [[String: Any]] {
        root[key] as? [[String: Any]] ?? []
    }
}
