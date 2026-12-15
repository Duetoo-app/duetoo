import Foundation

struct TransportVectors: Decodable {
    struct Ids: Decodable {
        var deviceId: String
        var hostId: String
        var nonceC: String
        var nonceH: String
        var sessionKeyK: String
        var transcript: String
    }

    struct Keys: Decodable {
        var ephCPriv: String
        var ephCPub: String
        var ephHPriv: String
        var ephHPub: String
        var ecdhZ: String
    }

    struct Derived: Decodable {
        var kRootFirstPair: String
        var kRootReconnect: String
        var keyHostToDevice: String
        var keyDeviceToHost: String
        var nonceSaltHostToDevice: String
        var nonceSaltDeviceToHost: String
        var reconnectKeyHostToDevice: String
        var reconnectKeyDeviceToHost: String
        var reconnectNonceSaltHostToDevice: String
        var reconnectNonceSaltDeviceToHost: String
        var confirmHostToDevice: String
        var confirmDeviceToHost: String
        var keyOfferSig: String
        var keyConfirmSig: String
    }

    struct Plaintexts: Decodable {
        var vidfAnnexB: String
        var touch13: String
        var permissionUpdate: String
    }

    struct Aead: Decodable {
        var vidfNonce0: String
        var vidfCiphertextAndTag: String
        var touchNonce0: String
        var touchCiphertextAndTag: String
        var permissionNonce1: String
        var permissionCiphertextAndTag: String
        var cryptoOnHostPayload: String
        var cryptoOnDevicePayload: String
        var reconnectCryptoOnHostPayload: String
        var reconnectCryptoOnDevicePayload: String
    }

    struct Frames: Decodable {
        var CRYPTO_ON_HOST: String
        var CRYPTO_ON_DEVICE: String
        var KEY_OFFER: String
        var KEY_CONFIRM: String
        var VIDF_ENCRYPTED: String
        var ETCH_ENCRYPTED: String
        var PERMISSION_UPDATE_ENCRYPTED: String
    }

    var version: Int
    var suiteId: Int
    var ids: Ids
    var keys: Keys
    var derived: Derived
    var plaintexts: Plaintexts
    var aead: Aead
    var frames: Frames
}

enum TransportVectorLoader {
    static func load() throws -> TransportVectors {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent(
                "protocol/fixtures/transport-v3.json"
            )
            if FileManager.default.fileExists(atPath: candidate.path) {
                let data = try Data(contentsOf: candidate)
                return try JSONDecoder().decode(TransportVectors.self, from: data)
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        throw NSError(
            domain: "TransportVectorLoader",
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "transport-v3.json not found from \(#filePath)"
            ]
        )
    }
}
