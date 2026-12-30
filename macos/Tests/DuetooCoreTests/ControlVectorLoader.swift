import Foundation
import DuetooCore

/// Loads `protocol/fixtures/control-v1.json` (Spec 029).
struct ControlVectors {
    let root: [String: Any]

    static func load() throws -> ControlVectors {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(
                "protocol/fixtures/control-v1.json"
            )
            if FileManager.default.fileExists(atPath: candidate.path) {
                let data = try Data(contentsOf: candidate)
                let json = try JSONSerialization.jsonObject(with: data)
                return ControlVectors(root: json as? [String: Any] ?? [:])
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        throw NSError(
            domain: "ControlVectors",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "control-v1.json not found"]
        )
    }

    func rows(_ key: String) -> [[String: Any]] {
        root[key] as? [[String: Any]] ?? []
    }

    func string(_ key: String) -> String {
        root[key] as? String ?? ""
    }

    func keyData(_ name: String) -> Data {
        ((root["keys"] as? [String: String])?[name] ?? "").hexData
    }

    func schedule() -> TrafficKeySchedule {
        TrafficKeySchedule(
            keyHostToDevice: keyData("keyHostToDevice"),
            keyDeviceToHost: keyData("keyDeviceToHost"),
            nonceSaltHostToDevice: keyData("nonceSaltHostToDevice"),
            nonceSaltDeviceToHost: keyData("nonceSaltDeviceToHost")
        )
    }
}

extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String { self[key] as? String ?? "" }
    func int(_ key: String) -> Int { self[key] as? Int ?? 0 }
    func bool(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func hex(_ key: String) -> Data { str(key).hexData }
}
