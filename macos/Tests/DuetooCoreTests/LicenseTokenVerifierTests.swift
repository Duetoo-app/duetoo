import CryptoKit
import XCTest
@testable import DuetooCore

final class LicenseTokenVerifierTests: XCTestCase {
    private func makeSignedToken(
        entity: TrialLicenseEntity,
        privateKey: Curve25519.Signing.PrivateKey
    ) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let payload = try encoder.encode(entity)
        let signature = try privateKey.signature(for: payload)
        return "\(LicenseTokenVerifier.encodeBase64Url(payload)).\(LicenseTokenVerifier.encodeBase64Url(signature))"
    }

    func testValidSignedTokenVerifiesAndDecodes() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let pubB64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
        let hostId = "sha256_host_abcdef1234567890"
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let entity = TrialLicenseEntity.localTrial(email: "mostafa@duetoo.app", hostId: hostId, now: now)

        let token = try makeSignedToken(entity: entity, privateKey: privateKey)
        let verified = try LicenseTokenVerifier.verify(
            token: token,
            rawPublicKeyBase64: pubB64,
            expectedHostId: hostId
        )
        XCTAssertEqual(verified.licenseId, entity.licenseId)
        XCTAssertEqual(verified.customerEmail, "mostafa@duetoo.app")
        XCTAssertEqual(verified.plan, .trial7d)
    }

    func testTamperedPayloadFailsVerification() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let pubB64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
        let hostId = "sha256_host_abcdef1234567890"
        let entity = TrialLicenseEntity.localTrial(email: "a@duetoo.app", hostId: hostId)
        let token = try makeSignedToken(entity: entity, privateKey: privateKey)
        let parts = token.split(separator: ".")
        let tamperedPayload = LicenseTokenVerifier.encodeBase64Url(Data("{\"plan\":\"pro\"}".utf8))
        let tamperedToken = "\(tamperedPayload).\(parts[1])"

        XCTAssertThrowsError(
            try LicenseTokenVerifier.verify(
                token: tamperedToken,
                rawPublicKeyBase64: pubB64,
                expectedHostId: hostId
            )
        ) { error in
            XCTAssertEqual(error as? LicenseTokenVerificationError, .invalidSignature)
        }
    }

    func testWrongHostIdThrowsHostMismatch() throws {
        let privateKey = Curve25519.Signing.PrivateKey()
        let pubB64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
        let entity = TrialLicenseEntity.localTrial(email: "a@duetoo.app", hostId: "host_A_1234567890")
        let token = try makeSignedToken(entity: entity, privateKey: privateKey)

        XCTAssertThrowsError(
            try LicenseTokenVerifier.verify(
                token: token,
                rawPublicKeyBase64: pubB64,
                expectedHostId: "host_B_9876543210"
            )
        ) { error in
            XCTAssertEqual(error as? LicenseTokenVerificationError, .hostMismatch)
        }
    }

    func testMalformedTokenAndWrongKeyFail() throws {
        let keyA = Curve25519.Signing.PrivateKey()
        let keyB = Curve25519.Signing.PrivateKey()
        let hostId = "host_1234567890123456"
        let entity = TrialLicenseEntity.localBeta(email: "b@duetoo.app", hostId: hostId)
        let token = try makeSignedToken(entity: entity, privateKey: keyA)

        XCTAssertThrowsError(
            try LicenseTokenVerifier.verify(
                token: "not-a-valid-token",
                rawPublicKeyBase64: keyA.publicKey.rawRepresentation.base64EncodedString(),
                expectedHostId: hostId
            )
        ) { error in
            XCTAssertEqual(error as? LicenseTokenVerificationError, .malformedToken)
        }

        XCTAssertThrowsError(
            try LicenseTokenVerifier.verify(
                token: token,
                rawPublicKeyBase64: keyB.publicKey.rawRepresentation.base64EncodedString(),
                expectedHostId: hostId
            )
        ) { error in
            XCTAssertEqual(error as? LicenseTokenVerificationError, .invalidSignature)
        }
    }
}
