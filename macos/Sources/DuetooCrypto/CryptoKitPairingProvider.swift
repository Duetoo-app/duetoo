import Foundation
import CryptoKit
import Security
import DuetooCore

/// CryptoKit implementation of pairing + AEAD (macOS).
public final class CryptoKitPairingProvider: PairingCryptoProvider, AeadCryptoProvider {
    public init() {}

    public func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    public func hmacSHA256(key: Data, message: Data) -> Data {
        let symmetric = SymmetricKey(data: key)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: symmetric))
    }

    public func hkdfSHA256(
        ikm: Data,
        salt: Data,
        info: Data,
        byteCount: Int
    ) -> Data {
        let key = SymmetricKey(data: ikm)
        let derived = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: key,
            salt: salt,
            info: info,
            outputByteCount: byteCount
        )
        return derived.withUnsafeBytes { Data($0) }
    }

    public func randomBytes(_ count: Int) -> Data {
        var data = Data(count: count)
        data.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            #if canImport(Security)
            _ = SecRandomCopyBytes(kSecRandomDefault, count, base)
            #else
            arc4random_buf(base, count)
            #endif
        }
        return data
    }

    public func generatePrivateKey() -> Data {
        let key = P256.KeyAgreement.PrivateKey()
        return Self.rawPrivateKey(key)
    }

    public func publicKey(privateKey: Data) throws -> Data {
        let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
        return key.publicKey.x963Representation
    }

    public func sharedSecret(privateKey: Data, peerPublicKey: Data) throws -> Data {
        let priv = try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKey)
        let peer = try P256.KeyAgreement.PublicKey(
            x963Representation: peerPublicKey
        )
        let secret = try priv.sharedSecretFromKeyAgreement(with: peer)
        return secret.withUnsafeBytes { Data($0) }
    }

    public func sign(privateKey: Data, message: Data) throws -> Data {
        let key = try P256.Signing.PrivateKey(rawRepresentation: privateKey)
        let signature = try key.signature(for: message)
        return signature.rawRepresentation
    }

    public func verify(publicKey: Data, message: Data, signature: Data) -> Bool {
        guard let key = try? P256.Signing.PublicKey(x963Representation: publicKey),
              let sig = try? P256.Signing.ECDSASignature(rawRepresentation: signature)
        else {
            return false
        }
        return key.isValidSignature(sig, for: message)
    }

    /// Build a private key Data from a fixed 32-byte scalar (tests / vectors).
    public static func privateKeyFromScalar(_ scalar: Data) throws -> Data {
        let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: scalar)
        return rawPrivateKey(key)
    }

    public static func publicKeyFromScalar(_ scalar: Data) throws -> Data {
        let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: scalar)
        return key.publicKey.x963Representation
    }

    private static func rawPrivateKey(_ key: P256.KeyAgreement.PrivateKey) -> Data {
        key.rawRepresentation
    }

    public func sealChaChaPoly(
        key: Data,
        nonce: Data,
        plaintext: Data,
        aad: Data
    ) throws -> Data {
        guard key.count == 32, nonce.count == 12 else {
            throw TransportCryptoError.invalidKey
        }
        let symmetric = SymmetricKey(data: key)
        let chaChaNonce = try ChaChaPoly.Nonce(data: nonce)
        let box = try ChaChaPoly.seal(
            plaintext,
            using: symmetric,
            nonce: chaChaNonce,
            authenticating: aad
        )
        return box.ciphertext + box.tag
    }

    public func openChaChaPoly(
        key: Data,
        nonce: Data,
        ciphertextAndTag: Data,
        aad: Data
    ) throws -> Data {
        guard key.count == 32, nonce.count == 12,
              ciphertextAndTag.count >= 16 else {
            throw TransportCryptoError.openFailed
        }
        let symmetric = SymmetricKey(data: key)
        let chaChaNonce = try ChaChaPoly.Nonce(data: nonce)
        // Copy slices — CryptoKit may trap on non-contiguous Data views.
        let tag = Data(ciphertextAndTag.suffix(16))
        let ciphertext = Data(ciphertextAndTag.dropLast(16))
        do {
            let box = try ChaChaPoly.SealedBox(
                nonce: chaChaNonce,
                ciphertext: ciphertext,
                tag: tag
            )
            return try ChaChaPoly.open(box, using: symmetric, authenticating: aad)
        } catch {
            throw TransportCryptoError.openFailed
        }
    }
}
