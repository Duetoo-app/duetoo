import Foundation

/// Wire codecs for Spec 015 encrypted video / touch / sealed DAUT payloads.
public enum EncryptedRecord {
    public static let vidfMagic: UInt32 = 0x5649_4446 // "VIDF"
    public static let etchMagic: UInt32 = 0x4554_4348 // "ETCH"
    public static let minBlob = TransportCrypto.overhead
    public static let maxVidfBlob = TransportCrypto.maxFramePlaintext
        + TransportCrypto.overhead

    public enum Decode: Equatable, Sendable {
        case needMore
        case reject
        case video(nonce: Data, ciphertextAndTag: Data, consumed: Int)
        case touch(nonce: Data, ciphertextAndTag: Data, consumed: Int)
    }

    public static func encodeVideo(
        nonce: Data,
        ciphertextAndTag: Data
    ) -> Data {
        precondition(nonce.count == TransportCrypto.nonceSize)
        var data = Data()
        appendU32(vidfMagic, to: &data)
        let size = UInt32(nonce.count + ciphertextAndTag.count)
        appendU32(size, to: &data)
        data.append(nonce)
        data.append(ciphertextAndTag)
        return data
    }

    public static func encodeTouch(
        nonce: Data,
        ciphertextAndTag: Data
    ) -> Data {
        precondition(nonce.count == TransportCrypto.nonceSize)
        var data = Data()
        appendU32(etchMagic, to: &data)
        let size = UInt16(nonce.count + ciphertextAndTag.count)
        appendU16(size, to: &data)
        data.append(nonce)
        data.append(ciphertextAndTag)
        return data
    }

    /// Seal a DAUT payload in place (outer type stays clear for demux).
    public static func encodeSealedDautPayload(
        nonce: Data,
        ciphertextAndTag: Data
    ) -> Data {
        nonce + ciphertextAndTag
    }

    public static func decodeSealedDautPayload(
        _ payload: Data
    ) -> (nonce: Data, ciphertextAndTag: Data)? {
        guard payload.count >= minBlob else { return nil }
        let nonce = payload.prefix(TransportCrypto.nonceSize)
        let rest = payload.dropFirst(TransportCrypto.nonceSize)
        return (Data(nonce), Data(rest))
    }

    public static func decode(_ data: Data) -> Decode {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return .needMore }
        let magic = readU32(bytes, 0)
        if magic == vidfMagic {
            guard bytes.count >= 8 else { return .needMore }
            let size = Int(readU32(bytes, 4))
            if size < minBlob || size > maxVidfBlob { return .reject }
            guard bytes.count >= 8 + size else { return .needMore }
            let blob = Data(bytes[8..<(8 + size)])
            let nonce = Data(blob.prefix(TransportCrypto.nonceSize))
            let ct = Data(blob.dropFirst(TransportCrypto.nonceSize))
            return .video(nonce: nonce, ciphertextAndTag: ct, consumed: 8 + size)
        }
        if magic == etchMagic {
            guard bytes.count >= 6 else { return .needMore }
            let size = Int(readU16(bytes, 4))
            if size < minBlob || size > 256 { return .reject }
            guard bytes.count >= 6 + size else { return .needMore }
            let blob = Data(bytes[6..<(6 + size)])
            let nonce = Data(blob.prefix(TransportCrypto.nonceSize))
            let ct = Data(blob.dropFirst(TransportCrypto.nonceSize))
            return .touch(nonce: nonce, ciphertextAndTag: ct, consumed: 6 + size)
        }
        return .reject
    }

    private static func appendU32(_ value: UInt32, to data: inout Data) {
        var be = value.bigEndian
        data.append(Data(bytes: &be, count: 4))
    }

    private static func appendU16(_ value: UInt16, to data: inout Data) {
        var be = value.bigEndian
        data.append(Data(bytes: &be, count: 2))
    }

    private static func readU16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    private static func readU32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }
}

/// CRYPTO_ON / KEY_OFFER / KEY_CONFIRM payload helpers.
public enum TransportFrames {
    public static let suiteChaCha: UInt8 = AeadSuite.chaCha20Poly1305.rawValue
    public static let roleHost: UInt8 = 1
    public static let roleDevice: UInt8 = 2
    public static let signatureSize = 64
    public static let ephPublicSize = 65
    /// Sealed CRYPTO_ON: nonce ‖ ciphertext(suite‖role) ‖ tag.
    public static let sealedCryptoOnSize = TransportCrypto.overhead + 2

    public struct CryptoOn: Equatable, Sendable {
        public var suiteId: UInt8
        public var role: UInt8

        public init(suiteId: UInt8 = suiteChaCha, role: UInt8) {
            self.suiteId = suiteId
            self.role = role
        }

        public func plaintext() -> Data {
            Data([suiteId, role])
        }

        public static func decodePlaintext(_ payload: Data) -> CryptoOn? {
            guard payload.count == 2 else { return nil }
            return CryptoOn(suiteId: payload[0], role: payload[1])
        }
    }

    public struct KeyOffer: Equatable, Sendable {
        public var ephH: Data
        public var hostSig: Data

        public init(ephH: Data, hostSig: Data) {
            self.ephH = ephH
            self.hostSig = hostSig
        }

        public func encode() -> Data? {
            guard ephH.count == ephPublicSize,
                  hostSig.count == signatureSize else { return nil }
            return ephH + hostSig
        }

        public static func decode(_ payload: Data) -> KeyOffer? {
            guard payload.count == ephPublicSize + signatureSize else {
                return nil
            }
            return KeyOffer(
                ephH: Data(payload.prefix(ephPublicSize)),
                hostSig: Data(payload.suffix(signatureSize))
            )
        }
    }

    public struct KeyConfirm: Equatable, Sendable {
        public var ephC: Data
        public var deviceSig: Data

        public init(ephC: Data, deviceSig: Data) {
            self.ephC = ephC
            self.deviceSig = deviceSig
        }

        public func encode() -> Data? {
            guard ephC.count == ephPublicSize,
                  deviceSig.count == signatureSize else { return nil }
            return ephC + deviceSig
        }

        public static func decode(_ payload: Data) -> KeyConfirm? {
            guard payload.count == ephPublicSize + signatureSize else {
                return nil
            }
            return KeyConfirm(
                ephC: Data(payload.prefix(ephPublicSize)),
                deviceSig: Data(payload.suffix(signatureSize))
            )
        }
    }
}
