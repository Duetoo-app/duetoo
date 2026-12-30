import Foundation

/// Capability `0x0010` message types (Spec 021 section 3.3).
public enum FileTransferMessageType {
    public static let offer: UInt16 = 0x0001
    public static let accept: UInt16 = 0x0002
    public static let decline: UInt16 = 0x0003
    public static let start: UInt16 = 0x0004
    public static let data: UInt16 = 0x0005
    public static let finish: UInt16 = 0x0006
    public static let result: UInt16 = 0x0007
}

/// Capability-owned error / result codes `0x0101…0x010C`.
public enum FileTransferErrorCode {
    public static let ok: UInt16 = 0x0000
    public static let declinedByUser: UInt16 = 0x0101
    public static let fileTooLarge: UInt16 = 0x0102
    public static let noSpace: UInt16 = 0x0103
    public static let busy: UInt16 = 0x0104
    public static let rateLimited: UInt16 = 0x0105
    public static let hashMismatch: UInt16 = 0x0106
    public static let ioError: UInt16 = 0x0107
    public static let sourceUnavailable: UInt16 = 0x0108
    public static let sizeMismatch: UInt16 = 0x0109
    public static let batchViolation: UInt16 = 0x010A
    public static let resumeRejected: UInt16 = 0x010B
    public static let filesDisabled: UInt16 = 0x010C
}

/// `CAPS` params for `FILE_TRANSFER` (TLV, ≤ 16 bytes).
public struct FileTransferParams: Equatable, Sendable {
    public static let tagMaxFileSize: UInt8 = 0x01
    public static let tagMaxConcurrent: UInt8 = 0x02
    public static let tagFeatureFlags: UInt8 = 0x03
    public static let featureResume: UInt8 = 0x01

    public static let defaults = FileTransferParams(
        maxFileSize: FileTransferLimits.maxFileSize,
        maxConcurrentIncoming: UInt8(FileTransferLimits.maxConcurrentIncoming),
        featureFlags: featureResume
    )

    public var maxFileSize: UInt64
    public var maxConcurrentIncoming: UInt8
    public var featureFlags: UInt8

    public init(
        maxFileSize: UInt64,
        maxConcurrentIncoming: UInt8,
        featureFlags: UInt8
    ) {
        self.maxFileSize = maxFileSize
        self.maxConcurrentIncoming = maxConcurrentIncoming
        self.featureFlags = featureFlags
    }

    public var resumeSupported: Bool {
        featureFlags & Self.featureResume != 0
    }

    public func encode() -> Data {
        var data = Data()
        data.append(Self.tagMaxFileSize)
        data.append(8)
        data.appendBigEndian(maxFileSize)
        data.append(Self.tagMaxConcurrent)
        data.append(1)
        data.append(maxConcurrentIncoming)
        data.append(Self.tagFeatureFlags)
        data.append(1)
        data.append(featureFlags)
        return data
    }

    public static func decode(_ data: Data) -> FileTransferParams {
        var params = defaults
        var seen = Set<UInt8>()
        let bytes = [UInt8](data)
        var offset = 0
        while offset + 2 <= bytes.count {
            let tag = bytes[offset]
            let length = Int(bytes[offset + 1])
            offset += 2
            guard offset + length <= bytes.count else { break }
            let value = Data(bytes[offset..<(offset + length)])
            offset += length
            guard seen.insert(tag).inserted else { continue }
            switch (tag, length) {
            case (tagMaxFileSize, 8):
                params.maxFileSize = UInt64(bigEndianBytes: [UInt8](value), at: 0)
            case (tagMaxConcurrent, 1):
                params.maxConcurrentIncoming = value[0]
            case (tagFeatureFlags, 1):
                params.featureFlags = value[0]
            default:
                continue
            }
        }
        return params
    }
}

/// Body of `OFFER` (Spec 021 section 3.3).
public struct FileOffer: Equatable, Sendable {
    public static let fixedHeader = 56
    public static let resumeFlag: UInt8 = 0x01

    public var transferId: Data
    public var batchId: Data
    public var batchIndex: UInt16
    public var batchCount: UInt16
    public var batchTotalSize: UInt64
    public var fileSize: UInt64
    public var modifiedMillis: Int64
    public var hashAlgo: UInt8
    public var flags: UInt8
    public var name: String
    public var mime: String

    public init(
        transferId: Data,
        batchId: Data,
        batchIndex: UInt16,
        batchCount: UInt16,
        batchTotalSize: UInt64,
        fileSize: UInt64,
        modifiedMillis: Int64,
        hashAlgo: UInt8,
        flags: UInt8,
        name: String,
        mime: String
    ) {
        self.transferId = transferId
        self.batchId = batchId
        self.batchIndex = batchIndex
        self.batchCount = batchCount
        self.batchTotalSize = batchTotalSize
        self.fileSize = fileSize
        self.modifiedMillis = modifiedMillis
        self.hashAlgo = hashAlgo
        self.flags = flags
        self.name = name
        self.mime = mime
    }

    public var resumeOfEarlierAttempt: Bool {
        flags & Self.resumeFlag != 0
    }

    public func encode() -> Data {
        let nameData = Data(name.utf8)
        let mimeData = Data(mime.utf8)
        guard transferId.count == 16,
              batchId.count == 8,
              (1...255).contains(nameData.count),
              mimeData.count <= FileTransferLimits.maxMimeBytes,
              (1...FileTransferLimits.maxBatchFiles).contains(Int(batchCount)),
              batchIndex < batchCount,
              hashAlgo == 1
        else { return Data() }
        var data = Data()
        data.append(transferId)
        data.append(batchId)
        data.appendBigEndian(batchIndex)
        data.appendBigEndian(batchCount)
        data.appendBigEndian(batchTotalSize)
        data.appendBigEndian(fileSize)
        data.appendBigEndian(UInt64(bitPattern: modifiedMillis))
        data.append(hashAlgo)
        data.append(flags)
        data.appendBigEndian(UInt16(nameData.count))
        data.append(nameData)
        data.append(UInt8(mimeData.count))
        data.append(mimeData)
        return data
    }

    public static func decode(_ body: Data) -> FileOffer? {
        let bytes = [UInt8](body)
        guard bytes.count >= fixedHeader + 1 else { return nil }
        let nameLen = Int(UInt16(bytes[54]) << 8 | UInt16(bytes[55]))
        guard (1...255).contains(nameLen),
              bytes.count >= fixedHeader + nameLen + 1
        else { return nil }
        let mimeLen = Int(bytes[fixedHeader + nameLen])
        guard mimeLen <= FileTransferLimits.maxMimeBytes,
              bytes.count == fixedHeader + nameLen + 1 + mimeLen
        else { return nil }
        let nameData = Data(bytes[fixedHeader..<(fixedHeader + nameLen)])
        let mimeData = Data(
            bytes[(fixedHeader + nameLen + 1)..<(fixedHeader + nameLen + 1 + mimeLen)]
        )
        guard let name = String(data: nameData, encoding: .utf8),
              mimeLen == 0 || String(data: mimeData, encoding: .utf8) != nil
        else { return nil }
        let mime = mimeLen == 0 ? "" : String(data: mimeData, encoding: .utf8)!
        let batchIndex = UInt16(bytes[24]) << 8 | UInt16(bytes[25])
        let batchCount = UInt16(bytes[26]) << 8 | UInt16(bytes[27])
        let hashAlgo = bytes[52]
        guard hashAlgo == 1,
              (1...FileTransferLimits.maxBatchFiles).contains(Int(batchCount)),
              batchIndex < batchCount
        else { return nil }
        return FileOffer(
            transferId: Data(bytes[0..<16]),
            batchId: Data(bytes[16..<24]),
            batchIndex: batchIndex,
            batchCount: batchCount,
            batchTotalSize: UInt64(bigEndianBytes: bytes, at: 28),
            fileSize: UInt64(bigEndianBytes: bytes, at: 36),
            modifiedMillis: Int64(bitPattern: UInt64(bigEndianBytes: bytes, at: 44)),
            hashAlgo: hashAlgo,
            flags: bytes[53],
            name: name,
            mime: mime
        )
    }
}

public struct FileAccept: Equatable, Sendable {
    public var transferId: Data
    public var resumeOffset: UInt64
    public var prefixHash: Data?

    public init(transferId: Data, resumeOffset: UInt64, prefixHash: Data?) {
        self.transferId = transferId
        self.resumeOffset = resumeOffset
        self.prefixHash = prefixHash
    }

    public func encode() -> Data? {
        guard transferId.count == 16 else { return nil }
        if resumeOffset == 0 {
            guard prefixHash == nil else { return nil }
            var data = transferId
            data.appendBigEndian(resumeOffset)
            return data
        }
        guard let prefixHash, prefixHash.count == 32 else { return nil }
        var data = transferId
        data.appendBigEndian(resumeOffset)
        data.append(prefixHash)
        return data
    }

    public static func decode(_ body: Data) -> FileAccept? {
        let bytes = [UInt8](body)
        guard bytes.count == 24 || bytes.count == 56 else { return nil }
        let transferId = Data(bytes[0..<16])
        let offset = UInt64(bigEndianBytes: bytes, at: 16)
        if offset == 0 {
            guard bytes.count == 24 else { return nil }
            return FileAccept(transferId: transferId, resumeOffset: 0, prefixHash: nil)
        }
        guard bytes.count == 56 else { return nil }
        return FileAccept(
            transferId: transferId,
            resumeOffset: offset,
            prefixHash: Data(bytes[24..<56])
        )
    }
}

public struct FileDecline: Equatable, Sendable {
    public var code: UInt16

    public init(code: UInt16) {
        self.code = code
    }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(code)
        return data
    }

    public static func decode(_ body: Data) -> FileDecline? {
        guard body.count == 2 else { return nil }
        let bytes = [UInt8](body)
        return FileDecline(code: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
    }
}

public struct FileStart: Equatable, Sendable {
    public var offset: UInt64

    public init(offset: UInt64) {
        self.offset = offset
    }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(offset)
        return data
    }

    public static func decode(_ body: Data) -> FileStart? {
        guard body.count == 8 else { return nil }
        return FileStart(offset: UInt64(bigEndianBytes: [UInt8](body), at: 0))
    }
}

public struct FileFinish: Equatable, Sendable {
    public var totalSize: UInt64
    public var hashAlgo: UInt8
    public var sha256: Data

    public init(totalSize: UInt64, hashAlgo: UInt8 = 1, sha256: Data) {
        self.totalSize = totalSize
        self.hashAlgo = hashAlgo
        self.sha256 = sha256
    }

    public func encode() -> Data? {
        guard hashAlgo == 1, sha256.count == 32 else { return nil }
        var data = Data()
        data.appendBigEndian(totalSize)
        data.append(hashAlgo)
        data.append(sha256)
        return data
    }

    public static func decode(_ body: Data) -> FileFinish? {
        let bytes = [UInt8](body)
        guard bytes.count == 41, bytes[8] == 1 else { return nil }
        return FileFinish(
            totalSize: UInt64(bigEndianBytes: bytes, at: 0),
            hashAlgo: bytes[8],
            sha256: Data(bytes[9..<41])
        )
    }
}

public struct FileResult: Equatable, Sendable {
    public var code: UInt16

    public init(code: UInt16) {
        self.code = code
    }

    public func encode() -> Data {
        var data = Data()
        data.appendBigEndian(code)
        return data
    }

    public static func decode(_ body: Data) -> FileResult? {
        guard body.count == 2 else { return nil }
        let bytes = [UInt8](body)
        return FileResult(code: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
    }
}

/// Helpers for building `DATA` bodies and control messages.
public enum FileTransferCodec {
    public static func encodeData(_ chunk: Data) -> Data? {
        guard (1...FileTransferLimits.chunkSize).contains(chunk.count) else {
            return nil
        }
        return chunk
    }

    public static func offerMessage(streamId: UInt32, offer: FileOffer) -> ControlMessage {
        ControlMessage(
            flags: [.mustUnderstand],
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: FileTransferMessageType.offer,
            streamId: streamId,
            body: offer.encode()
        )
    }

    public static func dataMessage(streamId: UInt32, chunk: Data) -> ControlMessage? {
        guard let body = encodeData(chunk) else { return nil }
        return ControlMessage(
            flags: [.flowControlled],
            capabilityId: ControlCapabilityId.fileTransfer,
            messageType: FileTransferMessageType.data,
            streamId: streamId,
            body: body
        )
    }
}

extension UInt64 {
    init(bigEndianBytes bytes: [UInt8], at offset: Int) {
        var value: UInt64 = 0
        for index in 0..<8 {
            value = (value << 8) | UInt64(bytes[offset + index])
        }
        self = value
    }
}
