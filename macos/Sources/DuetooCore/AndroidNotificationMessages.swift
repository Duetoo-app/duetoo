import CryptoKit
import Foundation

/// Capability `0x0020 NOTIFICATIONS` message types (Spec 023 §2.3).
public enum AndroidNotificationMessageType {
    public static let sourceState: UInt16 = 0x0001
    public static let sinkState: UInt16 = 0x0002
    public static let appInfo: UInt16 = 0x0010
    public static let iconRequest: UInt16 = 0x0011
    public static let iconData: UInt16 = 0x0012
    public static let post: UInt16 = 0x0020
    public static let remove: UInt16 = 0x0021
    public static let syncEnd: UInt16 = 0x0022
    public static let dismissRequest: UInt16 = 0x0030
}

/// Capability-owned ERROR codes for notifications (Spec 023 §2.1).
public enum AndroidNotificationErrorCode {
    public static let sinkOff: UInt16 = 0x0101
    public static let unknownApp: UInt16 = 0x0102
    public static let iconInvalid: UInt16 = 0x0103
    public static let direction: UInt16 = 0x0104
}

/// CAPS `params` flags for notifications.
public struct AndroidNotificationParamFlags: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let source = AndroidNotificationParamFlags(rawValue: 1 << 0)
    public static let sink = AndroidNotificationParamFlags(rawValue: 1 << 1)
    public static let dismissBack = AndroidNotificationParamFlags(rawValue: 1 << 2)
    public static let icons = AndroidNotificationParamFlags(rawValue: 1 << 3)
}

/// Decoded CAPS params for `0x0020` (unknown TLV tags ignored).
public struct AndroidNotificationParams: Equatable, Sendable {
    public static let defaultMaxIconBytes: UInt16 = 16_384
    public static let maxParamsBytes = 16

    public var flags: AndroidNotificationParamFlags
    public var maxIconBytes: UInt16?

    public init(
        flags: AndroidNotificationParamFlags = [],
        maxIconBytes: UInt16? = nil
    ) {
        self.flags = flags
        self.maxIconBytes = maxIconBytes
    }

    public func encode() -> Data {
        var data = Data()
        data.append(0x01)
        data.append(1)
        data.append(flags.rawValue)
        if let maxIconBytes {
            data.append(0x02)
            data.append(2)
            data.appendBigEndian(maxIconBytes)
        }
        return data
    }

    public static func decode(_ params: Data) -> AndroidNotificationParams? {
        guard params.count <= maxParamsBytes else { return nil }
        var flags: AndroidNotificationParamFlags = []
        var maxIcon: UInt16?
        var index = 0
        let bytes = [UInt8](params)
        while index < bytes.count {
            guard index + 2 <= bytes.count else { return nil }
            let tag = bytes[index]
            let len = Int(bytes[index + 1])
            index += 2
            guard index + len <= bytes.count else { return nil }
            let value = Array(bytes[index..<(index + len)])
            index += len
            switch tag {
            case 0x01:
                guard len == 1 else { return nil }
                flags = AndroidNotificationParamFlags(rawValue: value[0])
            case 0x02:
                guard len == 2 else { return nil }
                maxIcon = UInt16(value[0]) << 8 | UInt16(value[1])
            default:
                continue
            }
        }
        return AndroidNotificationParams(flags: flags, maxIconBytes: maxIcon)
    }
}

public enum AndroidNotificationSourceState: UInt8, Equatable, Sendable {
    case offByUser = 0
    case accessNotGranted = 1
    case listenerDisconnected = 2
    case active = 3
}

public enum AndroidNotificationContentMode: UInt8, Equatable, Sendable {
    case full = 0
    case appNameOnly = 1
}

public enum AndroidNotificationSinkState: UInt8, Equatable, Sendable {
    case off = 0
    case on = 1
    case osDenied = 2
    case unavailable = 3
    case askPending = 4
}

public struct AndroidNotificationPostFlags: OptionSet, Equatable, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let catchUp = AndroidNotificationPostFlags(rawValue: 1 << 0)
    public static let update = AndroidNotificationPostFlags(rawValue: 1 << 1)
    public static let redacted = AndroidNotificationPostFlags(rawValue: 1 << 2)
    public static let silent = AndroidNotificationPostFlags(rawValue: 1 << 3)
    public static let conversation = AndroidNotificationPostFlags(rawValue: 1 << 4)
}

public enum AndroidNotificationCategory: UInt8, Equatable, Sendable {
    case other = 0
    case message = 1
    case email = 2
    case call = 3
    case reminder = 4
    case social = 5
}

/// Wire codecs for Spec 023 notification messages.
public enum AndroidNotificationMessages {
    public static let maxTitleBytes = 256
    public static let maxTextBytes = 1_024
    public static let maxPackageBytes = 128
    public static let maxLabelBytes = 64
    public static let maxSyncIds = 100
    public static let iconFormatPng: UInt8 = 1

    public static func notifId(forKey key: String) -> UInt64 {
        let digest = SHA256.hash(data: Data(key.utf8))
        var value: UInt64 = 0
        for byte in digest.prefix(8) {
            value = (value << 8) | UInt64(byte)
        }
        return value
    }

    public static func iconHash(of png: Data) -> Data {
        Data(SHA256.hash(data: png).prefix(8))
    }

    // MARK: SOURCE_STATE

    public static func encodeSourceState(
        state: AndroidNotificationSourceState,
        contentMode: AndroidNotificationContentMode,
        flags: UInt8 = 0
    ) -> Data {
        Data([state.rawValue, contentMode.rawValue, flags])
    }

    // swiftlint:disable:next large_tuple
    public static func decodeSourceState(_ body: Data) -> (
        AndroidNotificationSourceState,
        AndroidNotificationContentMode,
        UInt8
    )? {
        let bytes = [UInt8](body)
        guard bytes.count >= 3,
              let state = AndroidNotificationSourceState(rawValue: bytes[0]),
              let mode = AndroidNotificationContentMode(rawValue: bytes[1])
        else { return nil }
        return (state, mode, bytes[2])
    }

    // MARK: SINK_STATE

    public static func encodeSinkState(
        state: AndroidNotificationSinkState,
        flags: UInt8
    ) -> Data {
        Data([state.rawValue, flags])
    }

    public static func decodeSinkState(_ body: Data) -> (
        AndroidNotificationSinkState,
        UInt8
    )? {
        let bytes = [UInt8](body)
        guard bytes.count >= 2,
              let state = AndroidNotificationSinkState(rawValue: bytes[0])
        else { return nil }
        return (state, bytes[1])
    }

    // MARK: APP_INFO

    public static func encodeAppInfo(
        appId: UInt16,
        iconHash: Data,
        packageName: String,
        label: String
    ) -> Data? {
        guard appId != 0, iconHash.count == 8 else { return nil }
        guard let pkg = encodeStr8(packageName, max: maxPackageBytes),
              let lbl = encodeStr8(label, max: maxLabelBytes)
        else { return nil }
        var data = Data()
        data.appendBigEndian(appId)
        data.append(iconHash)
        data.append(pkg)
        data.append(lbl)
        return data
    }

    // swiftlint:disable:next large_tuple
    public static func decodeAppInfo(_ body: Data) -> (
        appId: UInt16,
        iconHash: Data,
        packageName: String,
        label: String
    )? {
        var cursor = ByteCursor(body)
        guard let appId = cursor.readU16(), appId != 0,
              let hash = cursor.readBytes(8),
              let packageName = cursor.readStr8(max: maxPackageBytes),
              let label = cursor.readStr8(max: maxLabelBytes)
        else { return nil }
        return (appId, Data(hash), packageName, label)
    }

    // MARK: ICON_REQUEST

    public static func encodeIconRequest(appId: UInt16, iconHash: Data) -> Data? {
        guard appId != 0, iconHash.count == 8 else { return nil }
        var data = Data()
        data.appendBigEndian(appId)
        data.append(iconHash)
        return data
    }

    public static func decodeIconRequest(_ body: Data) -> (UInt16, Data)? {
        var cursor = ByteCursor(body)
        guard let appId = cursor.readU16(), appId != 0,
              let hash = cursor.readBytes(8)
        else { return nil }
        return (appId, Data(hash))
    }

    // MARK: ICON_DATA

    public static func encodeIconData(
        appId: UInt16,
        iconHash: Data,
        format: UInt8,
        png: Data,
        maxIconBytes: UInt16 = AndroidNotificationParams.defaultMaxIconBytes
    ) -> Data? {
        guard appId != 0, iconHash.count == 8, format == iconFormatPng,
              png.count <= Int(maxIconBytes)
        else { return nil }
        var data = Data()
        data.appendBigEndian(appId)
        data.append(iconHash)
        data.append(format)
        data.append(png)
        return data
    }

    public static func decodeIconData(
        _ body: Data,
        maxIconBytes: UInt16 = AndroidNotificationParams.defaultMaxIconBytes
        // swiftlint:disable:next large_tuple
    ) -> (appId: UInt16, iconHash: Data, format: UInt8, png: Data)? {
        var cursor = ByteCursor(body)
        guard let appId = cursor.readU16(), appId != 0,
              let hash = cursor.readBytes(8),
              let format = cursor.readU8(), format == iconFormatPng
        else { return nil }
        let png = Data(cursor.remaining)
        guard png.count <= Int(maxIconBytes) else { return nil }
        return (appId, Data(hash), format, png)
    }

    // MARK: POST

    // swiftlint:disable:next function_parameter_count
    public static func encodePost(
        notifId: UInt64,
        appId: UInt16,
        postedAtMs: UInt64,
        flags: AndroidNotificationPostFlags,
        category: AndroidNotificationCategory,
        title: String,
        text: String
    ) -> Data? {
        guard appId != 0 else { return nil }
        let truncatedTitle = truncateUtf8(title, maxBytes: maxTitleBytes)
        let truncatedText = truncateUtf8(text, maxBytes: maxTextBytes)
        guard let titleBytes = encodeStr16(truncatedTitle, max: maxTitleBytes),
              let textBytes = encodeStr16(truncatedText, max: maxTextBytes)
        else { return nil }
        var data = Data()
        data.appendBigEndian(notifId)
        data.appendBigEndian(appId)
        data.appendBigEndian(postedAtMs)
        data.appendBigEndian(flags.rawValue)
        data.append(category.rawValue)
        data.append(titleBytes)
        data.append(textBytes)
        return data
    }

    // swiftlint:disable:next large_tuple
    public static func decodePost(_ body: Data) -> (
        notifId: UInt64,
        appId: UInt16,
        postedAtMs: UInt64,
        flags: AndroidNotificationPostFlags,
        category: AndroidNotificationCategory,
        title: String,
        text: String
    )? {
        var cursor = ByteCursor(body)
        guard let notifId = cursor.readU64(),
              let appId = cursor.readU16(), appId != 0,
              let postedAtMs = cursor.readU64(),
              let flagsRaw = cursor.readU16(),
              let categoryRaw = cursor.readU8(),
              let category = AndroidNotificationCategory(rawValue: categoryRaw),
              let title = cursor.readStr16(max: maxTitleBytes),
              let text = cursor.readStr16(max: maxTextBytes)
        else { return nil }
        return (
            notifId,
            appId,
            postedAtMs,
            AndroidNotificationPostFlags(rawValue: flagsRaw),
            category,
            title,
            text
        )
    }

    // MARK: REMOVE / DISMISS

    public static func encodeNotifId(_ notifId: UInt64) -> Data {
        var data = Data()
        data.appendBigEndian(notifId)
        return data
    }

    public static func decodeNotifId(_ body: Data) -> UInt64? {
        var cursor = ByteCursor(body)
        return cursor.readU64()
    }

    // MARK: SYNC_END

    public static func encodeSyncEnd(ids: [UInt64]) -> Data? {
        guard ids.count <= maxSyncIds else { return nil }
        var data = Data()
        data.appendBigEndian(UInt16(ids.count))
        for id in ids {
            data.appendBigEndian(id)
        }
        return data
    }

    public static func decodeSyncEnd(_ body: Data) -> [UInt64]? {
        var cursor = ByteCursor(body)
        guard let count = cursor.readU16(), Int(count) <= maxSyncIds else {
            return nil
        }
        var ids: [UInt64] = []
        ids.reserveCapacity(Int(count))
        for _ in 0..<Int(count) {
            guard let id = cursor.readU64() else { return nil }
            ids.append(id)
        }
        return ids
    }

    // MARK: string helpers

    /// Truncates at a UTF-8 code-point boundary and appends `…` when shortened.
    public static func truncateUtf8(_ text: String, maxBytes: Int) -> String {
        let ellipsis = "…"
        let ellipsisBytes = Data(ellipsis.utf8)
        guard Data(text.utf8).count > maxBytes else { return text }
        let budget = max(0, maxBytes - ellipsisBytes.count)
        var data = Data()
        for character in text {
            let encoded = Data(String(character).utf8)
            if data.count + encoded.count > budget { break }
            data.append(encoded)
        }
        data.append(ellipsisBytes)
        return String(data: data, encoding: .utf8) ?? ellipsis
    }

    private static func encodeStr8(_ text: String, max: Int) -> Data? {
        let bytes = Data(text.utf8)
        guard bytes.count <= max, bytes.count <= 255 else { return nil }
        var data = Data([UInt8(bytes.count)])
        data.append(bytes)
        return data
    }

    private static func encodeStr16(_ text: String, max: Int) -> Data? {
        let bytes = Data(text.utf8)
        guard bytes.count <= max else { return nil }
        var data = Data()
        data.appendBigEndian(UInt16(bytes.count))
        data.append(bytes)
        return data
    }
}

private struct ByteCursor {
    private let bytes: [UInt8]
    private var index: Int

    init(_ data: Data) {
        bytes = [UInt8](data)
        index = 0
    }

    var remaining: ArraySlice<UInt8> { bytes[index...] }

    mutating func readU8() -> UInt8? {
        guard index < bytes.count else { return nil }
        defer { index += 1 }
        return bytes[index]
    }

    mutating func readU16() -> UInt16? {
        guard index + 2 <= bytes.count else { return nil }
        let value = UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1])
        index += 2
        return value
    }

    mutating func readU64() -> UInt64? {
        guard index + 8 <= bytes.count else { return nil }
        var value: UInt64 = 0
        for offset in 0..<8 {
            value = (value << 8) | UInt64(bytes[index + offset])
        }
        index += 8
        return value
    }

    mutating func readBytes(_ count: Int) -> [UInt8]? {
        guard count >= 0, index + count <= bytes.count else { return nil }
        let slice = Array(bytes[index..<(index + count)])
        index += count
        return slice
    }

    mutating func readStr8(max: Int) -> String? {
        guard let length = readU8().map(Int.init), length <= max,
              let raw = readBytes(length),
              let text = String(bytes: raw, encoding: .utf8)
        else { return nil }
        return text
    }

    mutating func readStr16(max: Int) -> String? {
        guard let length = readU16().map(Int.init), length <= max,
              let raw = readBytes(length),
              let text = String(bytes: raw, encoding: .utf8)
        else { return nil }
        return text
    }
}
