import Foundation
import Security
import DuetooCore
import DuetooCrypto

/// Loads or creates the Mac host identity key in Keychain.
enum HostIdentityStore {
    private static let service = "app.duetoo.host-identity"

    struct Stored: Codable {
        var hostId: Data
        var privateKey: Data
        var publicKey: Data
        var hostName: String
    }

    static func loadOrCreate(
        crypto: PairingCryptoProvider,
        hostName: String
    ) -> (HostIdentity, keychainAvailable: Bool) {
        if let existing = load() {
            return (
                HostIdentity(
                    hostId: existing.hostId,
                    privateKey: existing.privateKey,
                    publicKey: existing.publicKey,
                    hostName: existing.hostName.isEmpty ? hostName : existing.hostName
                ),
                true
            )
        }
        let privateKey = crypto.generatePrivateKey()
        guard let publicKey = try? crypto.publicKey(privateKey: privateKey) else {
            // Ephemeral in-memory identity; Keychain unavailable.
            return (
                HostIdentity(
                    hostId: crypto.randomBytes(16),
                    privateKey: privateKey,
                    publicKey: Data(repeating: 0, count: 65),
                    hostName: hostName
                ),
                false
            )
        }
        let identity = HostIdentity(
            hostId: crypto.randomBytes(16),
            privateKey: privateKey,
            publicKey: publicKey,
            hostName: hostName
        )
        let ok = save(Stored(
            hostId: identity.hostId,
            privateKey: identity.privateKey,
            publicKey: identity.publicKey,
            hostName: identity.hostName
        ))
        return (identity, ok)
    }

    private static func load() -> Stored? {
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
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    private static func save(_ stored: Stored) -> Bool {
        guard let data = try? JSONEncoder().encode(stored) else { return false }
        SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ] as CFDictionary)
        let status = SecItemAdd(
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: "host",
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            ] as CFDictionary,
            nil
        )
        return status == errSecSuccess
    }
}
