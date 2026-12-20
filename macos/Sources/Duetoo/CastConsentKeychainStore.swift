import DuetooCore
import Foundation
import Security

/// Keychain-backed CastConsentStore (separate from TrustRecord).
final class CastConsentKeychainStore: CastConsentStore {
    private let service = "com.dutoo.dutoo.cast-consent"

    func load(deviceId: Data, epoch: TrustEpoch) -> CastConsent {
        let key = storageKey(deviceId)
        guard let data = read(key: key), data.count >= 9 else { return .unset }
        var storedEpoch: UInt64 = 0
        for idx in 0..<8 {
            storedEpoch = (storedEpoch << 8) | UInt64(data[idx])
        }
        guard storedEpoch == epoch.rawValue else { return .unset }
        switch data[8] {
        case 1: return .allowed
        case 2: return .denied
        default: return .unset
        }
    }

    func save(deviceId: Data, epoch: TrustEpoch, consent: CastConsent) {
        var payload = Data()
        var be = epoch.rawValue.bigEndian
        withUnsafeBytes(of: &be) { payload.append(contentsOf: $0) }
        let code: UInt8
        switch consent {
        case .unset: code = 0
        case .allowed: code = 1
        case .denied: code = 2
        }
        payload.append(code)
        write(key: storageKey(deviceId), data: payload)
    }

    func clear(deviceId: Data) {
        delete(key: storageKey(deviceId))
    }

    private func storageKey(_ deviceId: Data) -> String {
        deviceId.map { String(format: "%02x", $0) }.joined()
    }

    private func read(key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    private func write(key: String, data: Data) {
        delete(key: key)
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data
        ]
        SecItemAdd(add as CFDictionary, nil)
    }

    private func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}
