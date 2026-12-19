import Foundation
import Darwin

/// Spec 015 — AEAD seal/open injected beside pairing primitives.
public protocol AeadCryptoProvider: AnyObject {
    /// Returns ciphertext ‖ 16-byte tag.
    func sealChaChaPoly(
        key: Data,
        nonce: Data,
        plaintext: Data,
        aad: Data
    ) throws -> Data

    /// `ciphertextAndTag` is ciphertext ‖ 16-byte tag.
    func openChaChaPoly(
        key: Data,
        nonce: Data,
        ciphertextAndTag: Data,
        aad: Data
    ) throws -> Data
}

public enum TransportCryptoError: Error, Equatable {
    case invalidNonce
    case invalidKey
    case openFailed
    case nonceExhausted
    case suiteMismatch
    case cryptoNotReady
    case plaintextRejected
    case confirmMismatch
}

/// Direction for nonce counters and AAD.
public enum TransportDirection: UInt8, Equatable, Sendable {
    case hostToDevice = 0
    case deviceToHost = 1
}

/// ChaCha20-Poly1305 suite id carried in CRYPTO_ON (Decision 10).
public enum AeadSuite: UInt8, Equatable, Sendable {
    case chaCha20Poly1305 = 1
}

/// Domain-separated HKDF schedule and directional AEAD (Spec 015).
public enum TransportCrypto {
    public static let rootInfo = Data("DUETOO-v3/root".utf8)
    public static let reconnectInfo = Data("DUETOO-v3/reconnect-session".utf8)
    public static let keyHostToDeviceInfo = Data("DUETOO-v3/key-host-to-device".utf8)
    public static let keyDeviceToHostInfo = Data("DUETOO-v3/key-device-to-host".utf8)
    public static let nonceSaltInfo = Data("DUETOO-v3/nonce-salt".utf8)
    public static let confirmHostToDeviceInfo =
        Data("DUETOO-v3/confirm-host-to-device".utf8)
    public static let confirmDeviceToHostInfo =
        Data("DUETOO-v3/confirm-device-to-host".utf8)
    public static let confirmAadPrefix = Data("CRYPTO_ON".utf8)

    public static let aadVidf = Data("VIDF".utf8)
    public static let aadEtch = Data("ETCH".utf8)
    public static let aadDaut = Data("DAUT".utf8)
    public static let aadCtrl = Data("CTRL".utf8)

    public static let maxFramePlaintext = 2_000_000
    public static let nonceSize = 12
    public static let tagSize = 16
    public static let overhead = nonceSize + tagSize
    /// Fixed nonce for sealed CRYPTO_ON confirm (confirm keys are one-shot).
    public static let confirmNonce = Data(repeating: 0, count: nonceSize)

    public static func rootFromSessionKey(
        crypto: PairingCryptoProvider,
        sessionKey: Data,
        transcript: Data
    ) -> Data {
        crypto.hkdfSHA256(
            ikm: sessionKey,
            salt: Data(),
            info: rootInfo + transcript,
            byteCount: 32
        )
    }

    // swiftlint:disable:next function_parameter_count
    public static func rootFromReconnectEcdh(
        crypto: PairingCryptoProvider,
        sharedZ: Data,
        nonceC: Data,
        nonceH: Data,
        deviceId: Data,
        hostId: Data
    ) -> Data {
        var info = reconnectInfo
        info.append(deviceId)
        info.append(hostId)
        return crypto.hkdfSHA256(
            ikm: sharedZ,
            salt: nonceC + nonceH,
            info: info,
            byteCount: 32
        )
    }

    public static func schedule(
        crypto: PairingCryptoProvider,
        kRoot: Data
    ) -> TrafficKeySchedule {
        let h2d = crypto.hkdfSHA256(
            ikm: kRoot,
            salt: Data(),
            info: keyHostToDeviceInfo,
            byteCount: 32
        )
        let d2h = crypto.hkdfSHA256(
            ikm: kRoot,
            salt: Data(),
            info: keyDeviceToHostInfo,
            byteCount: 32
        )
        let salts = crypto.hkdfSHA256(
            ikm: kRoot,
            salt: Data(),
            info: nonceSaltInfo,
            byteCount: 8
        )
        return TrafficKeySchedule(
            keyHostToDevice: h2d,
            keyDeviceToHost: d2h,
            nonceSaltHostToDevice: Data(salts.prefix(4)),
            nonceSaltDeviceToHost: Data(salts.suffix(4))
        )
    }

    public static func confirmKeys(
        crypto: PairingCryptoProvider,
        kRoot: Data
    ) -> (hostToDevice: Data, deviceToHost: Data) {
        let h2d = crypto.hkdfSHA256(
            ikm: kRoot,
            salt: Data(),
            info: confirmHostToDeviceInfo,
            byteCount: 32
        )
        let d2h = crypto.hkdfSHA256(
            ikm: kRoot,
            salt: Data(),
            info: confirmDeviceToHostInfo,
            byteCount: 32
        )
        return (h2d, d2h)
    }

    public static func confirmAad(direction: TransportDirection) -> Data {
        confirmAadPrefix + Data([direction.rawValue])
    }

    public static func sealConfirm(
        aead: AeadCryptoProvider,
        key: Data,
        direction: TransportDirection,
        plaintext: Data
    ) throws -> Data {
        let sealed = try aead.sealChaChaPoly(
            key: key,
            nonce: confirmNonce,
            plaintext: plaintext,
            aad: confirmAad(direction: direction)
        )
        return confirmNonce + sealed
    }

    public static func openConfirm(
        aead: AeadCryptoProvider,
        key: Data,
        direction: TransportDirection,
        blob: Data
    ) throws -> Data {
        guard blob.count >= overhead else {
            throw TransportCryptoError.openFailed
        }
        let nonce = Data(blob.prefix(nonceSize))
        let ct = Data(blob.dropFirst(nonceSize))
        guard PairingCrypto.constantTimeEqual(nonce, confirmNonce) else {
            throw TransportCryptoError.invalidNonce
        }
        return try aead.openChaChaPoly(
            key: key,
            nonce: nonce,
            ciphertextAndTag: ct,
            aad: confirmAad(direction: direction)
        )
    }

    public static func nonce(saltPrefix: Data, counter: UInt64) -> Data {
        precondition(saltPrefix.count == 4)
        var data = saltPrefix
        var be = counter.bigEndian
        withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
        return data
    }

    public static func aad(
        kind: EncryptedRecordKind,
        direction: TransportDirection,
        dautType: UInt8? = nil
    ) -> Data {
        switch kind {
        case .video:
            return aadVidf + Data([direction.rawValue])
        case .touch:
            return aadEtch + Data([direction.rawValue])
        case .ctrl:
            return aadCtrl + Data([direction.rawValue])
        case .control:
            var data = aadDaut
            data.append(dautType ?? 0)
            data.append(direction.rawValue)
            return data
        }
    }
}

public struct TrafficKeySchedule: Equatable, Sendable {
    public var keyHostToDevice: Data
    public var keyDeviceToHost: Data
    public var nonceSaltHostToDevice: Data
    public var nonceSaltDeviceToHost: Data

    public init(
        keyHostToDevice: Data,
        keyDeviceToHost: Data,
        nonceSaltHostToDevice: Data,
        nonceSaltDeviceToHost: Data
    ) {
        self.keyHostToDevice = keyHostToDevice
        self.keyDeviceToHost = keyDeviceToHost
        self.nonceSaltHostToDevice = nonceSaltHostToDevice
        self.nonceSaltDeviceToHost = nonceSaltDeviceToHost
    }

    public func key(for direction: TransportDirection) -> Data {
        switch direction {
        case .hostToDevice: return keyHostToDevice
        case .deviceToHost: return keyDeviceToHost
        }
    }

    public func salt(for direction: TransportDirection) -> Data {
        switch direction {
        case .hostToDevice: return nonceSaltHostToDevice
        case .deviceToHost: return nonceSaltDeviceToHost
        }
    }

    /// Overwrite key material in place (best-effort wipe).
    public mutating func zeroize() {
        keyHostToDevice.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, !raw.isEmpty {
                memset(base, 0, raw.count)
            }
        }
        keyDeviceToHost.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, !raw.isEmpty {
                memset(base, 0, raw.count)
            }
        }
        nonceSaltHostToDevice.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, !raw.isEmpty {
                memset(base, 0, raw.count)
            }
        }
        nonceSaltDeviceToHost.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, !raw.isEmpty {
                memset(base, 0, raw.count)
            }
        }
    }
}

public enum EncryptedRecordKind: Equatable, Sendable {
    case video
    case touch
    case control
    case ctrl
}

/// Monotonic directional counters + seal/open helpers for one TCP session.
public final class SessionCryptoState {
    public private(set) var schedule: TrafficKeySchedule
    public private(set) var sendCounter: UInt64 = 0
    public private(set) var recvCounter: UInt64 = 0
    public let sendDirection: TransportDirection
    public let recvDirection: TransportDirection
    private var confirmSendKey: Data
    private var confirmRecvKey: Data

    private let aead: AeadCryptoProvider
    private let maxCounter: UInt64 = 1 << 62

    public init(
        schedule: TrafficKeySchedule,
        aead: AeadCryptoProvider,
        roleIsHost: Bool,
        confirmKeys: (hostToDevice: Data, deviceToHost: Data)
    ) {
        self.schedule = schedule
        self.aead = aead
        if roleIsHost {
            self.sendDirection = .hostToDevice
            self.recvDirection = .deviceToHost
            self.confirmSendKey = confirmKeys.hostToDevice
            self.confirmRecvKey = confirmKeys.deviceToHost
        } else {
            self.sendDirection = .deviceToHost
            self.recvDirection = .hostToDevice
            self.confirmSendKey = confirmKeys.deviceToHost
            self.confirmRecvKey = confirmKeys.hostToDevice
        }
    }

    public convenience init(
        schedule: TrafficKeySchedule,
        aead: AeadCryptoProvider,
        roleIsHost: Bool,
        crypto: PairingCryptoProvider,
        kRoot: Data
    ) {
        self.init(
            schedule: schedule,
            aead: aead,
            roleIsHost: roleIsHost,
            confirmKeys: TransportCrypto.confirmKeys(crypto: crypto, kRoot: kRoot)
        )
    }

    public convenience init(
        crypto: PairingCryptoProvider & AeadCryptoProvider,
        kRoot: Data,
        roleIsHost: Bool
    ) {
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        self.init(
            schedule: schedule,
            aead: crypto,
            roleIsHost: roleIsHost,
            crypto: crypto,
            kRoot: kRoot
        )
    }

    public func sealConfirm(plaintext: Data) throws -> Data {
        try TransportCrypto.sealConfirm(
            aead: aead,
            key: confirmSendKey,
            direction: sendDirection,
            plaintext: plaintext
        )
    }

    public func openConfirm(blob: Data) throws -> Data {
        try TransportCrypto.openConfirm(
            aead: aead,
            key: confirmRecvKey,
            direction: recvDirection,
            blob: blob
        )
    }

    public func seal(
        kind: EncryptedRecordKind,
        plaintext: Data,
        dautType: UInt8? = nil
    ) throws -> (nonce: Data, ciphertextAndTag: Data) {
        guard sendCounter < maxCounter else {
            throw TransportCryptoError.nonceExhausted
        }
        guard plaintext.count <= TransportCrypto.maxFramePlaintext else {
            throw TransportCryptoError.plaintextRejected
        }
        let salt = schedule.salt(for: sendDirection)
        let nonce = TransportCrypto.nonce(saltPrefix: salt, counter: sendCounter)
        let aad = TransportCrypto.aad(
            kind: kind,
            direction: sendDirection,
            dautType: dautType
        )
        let sealed = try aead.sealChaChaPoly(
            key: schedule.key(for: sendDirection),
            nonce: nonce,
            plaintext: plaintext,
            aad: aad
        )
        sendCounter &+= 1
        return (nonce, sealed)
    }

    public func open(
        kind: EncryptedRecordKind,
        nonce: Data,
        ciphertextAndTag: Data,
        dautType: UInt8? = nil
    ) throws -> Data {
        guard recvCounter < maxCounter else {
            throw TransportCryptoError.nonceExhausted
        }
        guard nonce.count == TransportCrypto.nonceSize else {
            throw TransportCryptoError.invalidNonce
        }
        let expected = TransportCrypto.nonce(
            saltPrefix: schedule.salt(for: recvDirection),
            counter: recvCounter
        )
        guard nonce == expected else {
            throw TransportCryptoError.invalidNonce
        }
        let aad = TransportCrypto.aad(
            kind: kind,
            direction: recvDirection,
            dautType: dautType
        )
        let plain = try aead.openChaChaPoly(
            key: schedule.key(for: recvDirection),
            nonce: nonce,
            ciphertextAndTag: ciphertextAndTag,
            aad: aad
        )
        recvCounter &+= 1
        return plain
    }

    public func zeroize() {
        schedule.zeroize()
        confirmSendKey.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, !raw.isEmpty {
                memset(base, 0, raw.count)
            }
        }
        confirmRecvKey.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, !raw.isEmpty {
                memset(base, 0, raw.count)
            }
        }
        sendCounter = maxCounter
        recvCounter = maxCounter
    }
}
