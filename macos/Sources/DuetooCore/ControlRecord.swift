import Foundation

/// Outer framing of the encrypted control record: `CTRL ‖ u32 length ‖ blob`.
public enum ControlRecord {
    public static let magic: UInt32 = 0x4354_524C // "CTRL"
    public static let maxPlaintext = 65_536
    public static let minBlob = TransportCrypto.overhead + ControlMessage.headerSize
    public static let maxBlob = TransportCrypto.overhead + maxPlaintext

    public enum Decode: Equatable, Sendable {
        case needMore
        case reject
        case record(nonce: Data, ciphertextAndTag: Data, consumed: Int)
    }

    public static func encode(nonce: Data, ciphertextAndTag: Data) -> Data {
        precondition(nonce.count == TransportCrypto.nonceSize)
        var data = Data()
        data.appendBigEndian(magic)
        data.appendBigEndian(UInt32(nonce.count + ciphertextAndTag.count))
        data.append(nonce)
        data.append(ciphertextAndTag)
        return data
    }

    /// Rejects an out-of-range length before the body is buffered.
    public static func decode(_ data: Data) -> Decode {
        let bytes = [UInt8](data.prefix(8))
        guard bytes.count >= 4 else { return .needMore }
        guard UInt32(bigEndianBytes: bytes, at: 0) == magic else {
            return .reject
        }
        guard bytes.count >= 8 else { return .needMore }
        let size = Int(UInt32(bigEndianBytes: bytes, at: 4))
        guard (minBlob...maxBlob).contains(size) else { return .reject }
        guard data.count >= 8 + size else { return .needMore }
        let blob = data.dropFirst(8).prefix(size)
        return .record(
            nonce: Data(blob.prefix(TransportCrypto.nonceSize)),
            ciphertextAndTag: Data(blob.dropFirst(TransportCrypto.nonceSize)),
            consumed: 8 + size
        )
    }
}
