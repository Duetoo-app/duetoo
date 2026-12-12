import Foundation
import Security
import DuetooCore

/// macOS Keychain-backed trusted device store. Fail-closed on any Keychain error.
final class KeychainTrustedDeviceStore: TrustedDeviceStore {
    private let servicePrefix = "app.duetoo.trusted-device."
    private(set) var isAvailable = true
    private let capacity: Int

    init(capacity: Int = 32) {
        self.capacity = capacity
    }

    func list() throws -> [TrustRecord] {
        guard isAvailable else { throw TrustedStoreError.unavailable }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.duetoo.trusted-device",
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true
        ]
        // Per-device items use account = deviceId hex; service = prefix + hex.
        var result: CFTypeRef?
        let status = SecItemCopyMatching(
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecMatchLimit as String: kSecMatchLimitAll,
                kSecReturnAttributes as String: true,
                kSecReturnData as String: true
            ] as CFDictionary,
            &result
        )
        _ = query
        if status == errSecItemNotFound {
            return []
        }
        guard status == errSecSuccess, let items = result as? [[String: Any]] else {
            isAvailable = false
            throw TrustedStoreError.unavailable
        }
        return items.compactMap { item -> TrustRecord? in
            guard let service = item[kSecAttrService as String] as? String,
                  service.hasPrefix(servicePrefix),
                  let data = item[kSecValueData as String] as? Data else {
                return nil
            }
            return decode(data)
        }
    }

    func get(deviceId: Data) throws -> TrustRecord? {
        guard isAvailable else { throw TrustedStoreError.unavailable }
        let service = servicePrefix + deviceId.map { String(format: "%02x", $0) }.joined()
        var result: CFTypeRef?
        let status = SecItemCopyMatching(
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecReturnData as String: true
            ] as CFDictionary,
            &result
        )
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            isAvailable = false
            throw TrustedStoreError.unavailable
        }
        return decode(data)
    }

    func upsert(_ record: TrustRecord) throws {
        guard isAvailable else { throw TrustedStoreError.unavailable }
        let existing = (try? list()) ?? []
        if existing.first(where: { $0.deviceId == record.deviceId }) == nil,
           existing.count >= capacity {
            throw TrustedStoreError.capacityReached
        }
        let service = servicePrefix + record.deviceId.map {
            String(format: "%02x", $0)
        }.joined()
        let payload = encode(record)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        let update: [String: Any] = [
            kSecValueData as String: payload,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = payload
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            add[kSecAttrAccount as String] = "device"
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            if addStatus != errSecSuccess {
                isAvailable = false
                throw TrustedStoreError.unavailable
            }
        } else if updateStatus != errSecSuccess {
            isAvailable = false
            throw TrustedStoreError.unavailable
        }
    }

    func delete(deviceId: Data) throws {
        guard isAvailable else { throw TrustedStoreError.unavailable }
        let service = servicePrefix + deviceId.map {
            String(format: "%02x", $0)
        }.joined()
        let status = SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ] as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            isAvailable = false
            throw TrustedStoreError.unavailable
        }
    }

    func updatePermission(deviceId: Data, permission: DevicePermission) throws {
        guard var record = try get(deviceId: deviceId) else {
            throw TrustedStoreError.notFound
        }
        record.permission = permission
        try upsert(record)
    }

    private struct Payload: Codable {
        var name: String
        var devicePub: Data
        var permission: UInt8
        var createdAt: UInt64
        var deviceId: Data
    }

    private func encode(_ record: TrustRecord) -> Data {
        let payload = Payload(
            name: record.name,
            devicePub: record.devicePub,
            permission: record.permission.rawValue,
            createdAt: record.createdAt,
            deviceId: record.deviceId
        )
        return (try? JSONEncoder().encode(payload)) ?? Data()
    }

    private func decode(_ data: Data) -> TrustRecord? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let permission = DevicePermission(rawValue: payload.permission) else {
            return nil
        }
        return TrustRecord(
            deviceId: payload.deviceId,
            devicePub: payload.devicePub,
            name: payload.name,
            permission: permission,
            createdAt: payload.createdAt
        )
    }
}
