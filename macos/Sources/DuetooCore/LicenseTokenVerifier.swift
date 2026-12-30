import CryptoKit
import Foundation

/// Spec 053 — Errors thrown when verifying an offline Ed25519-signed License Entity token.
public enum LicenseTokenVerificationError: Error, Equatable, Sendable {
    case malformedToken
    case invalidPublicKey
    case invalidSignature
    case invalidPayload
    case hostMismatch
}

/// Spec 053 — Pure-Swift offline Ed25519 verifier for `<base64url(payload)>.<base64url(sig)>`
/// tokens issued by the Duetoo Cloudflare Worker (`backend/licensing`).
public enum LicenseTokenVerifier {
    public static func verify(
        token: String,
        rawPublicKeyBase64: String,
        expectedHostId: String
    ) throws -> TrialLicenseEntity {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            throw LicenseTokenVerificationError.malformedToken
        }
        guard let payloadData = decodeBase64Url(String(parts[0])),
              let signatureData = decodeBase64Url(String(parts[1]))
        else {
            throw LicenseTokenVerificationError.malformedToken
        }
        guard let pubKeyData = Data(base64Encoded: rawPublicKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubKeyData)
        else {
            throw LicenseTokenVerificationError.invalidPublicKey
        }
        guard publicKey.isValidSignature(signatureData, for: payloadData) else {
            throw LicenseTokenVerificationError.invalidSignature
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entity = try? decoder.decode(TrialLicenseEntity.self, from: payloadData) else {
            throw LicenseTokenVerificationError.invalidPayload
        }
        guard entity.boundHostId == expectedHostId else {
            throw LicenseTokenVerificationError.hostMismatch
        }
        return entity
    }

    public static func decodeBase64Url(_ input: String) -> Data? {
        var normalized = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder > 0 {
            normalized.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: normalized)
    }

    public static func encodeBase64Url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
