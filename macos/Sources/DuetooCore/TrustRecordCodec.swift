import Foundation

/// JSON codec for Keychain trust blobs (additive `displayMode`, missing ⇒ Mirror).
public enum TrustRecordCodec {
    private struct Payload: Codable {
        var name: String
        var devicePub: Data
        var permission: UInt8
        var createdAt: UInt64
        var deviceId: Data
        var displayMode: UInt8?
    }

    public static func encode(_ records: [TrustRecord]) -> Data {
        let payloads = records.map {
            Payload(
                name: $0.name,
                devicePub: $0.devicePub,
                permission: $0.permission.rawValue,
                createdAt: $0.createdAt,
                deviceId: $0.deviceId,
                displayMode: $0.displayMode.rawValue
            )
        }
        return (try? JSONEncoder().encode(payloads)) ?? Data("[]".utf8)
    }

    public static func decode(_ data: Data) -> [TrustRecord] {
        guard let payloads = try? JSONDecoder().decode([Payload].self, from: data) else {
            return []
        }
        return payloads.compactMap { payload -> TrustRecord? in
            guard let permission = DevicePermission(rawValue: payload.permission) else {
                return nil
            }
            let mode = DisplayMode(rawValue: payload.displayMode ?? 0) ?? .mirror
            return TrustRecord(
                deviceId: payload.deviceId,
                devicePub: payload.devicePub,
                name: payload.name,
                permission: permission,
                createdAt: payload.createdAt,
                displayMode: mode
            )
        }
    }
}
