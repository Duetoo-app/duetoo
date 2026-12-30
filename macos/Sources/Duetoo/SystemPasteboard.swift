import AppKit
import DuetooCore

/// Thin `NSPasteboard.general` adapter (Spec 022).
final class SystemPasteboard: PasteboardPort {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    var changeCount: Int { pasteboard.changeCount }

    func typeSnapshot() -> PasteboardTypeSnapshot {
        let types = Set((pasteboard.types ?? []).map(\.rawValue))
        let source = pasteboard.string(
            forType: NSPasteboard.PasteboardType(
                ClipboardPasteboardType.source
            )
        )
        return PasteboardTypeSnapshot(types: types, sourceBundleId: source)
    }

    func readString() -> Data? {
        guard let string = pasteboard.string(forType: .string) else { return nil }
        return Data(string.utf8)
    }

    func readDuetooMarker() -> Data? {
        pasteboard.data(
            forType: NSPasteboard.PasteboardType(ClipboardPasteboardType.duetooClip)
        )
    }

    func write(
        text: Data,
        clipId: UInt64,
        concealed: Bool
    ) -> ClipboardWriteResult {
        guard let string = String(data: text, encoding: .utf8) else {
            return .failed
        }
        var marker = Data(count: 8)
        for index in 0..<8 {
            marker[index] = UInt8((clipId >> (56 - index * 8)) & 0xFF)
        }
        pasteboard.clearContents()
        let ok = pasteboard.setString(string, forType: .string)
        _ = pasteboard.setData(
            marker,
            forType: NSPasteboard.PasteboardType(ClipboardPasteboardType.duetooClip)
        )
        if concealed {
            _ = pasteboard.setData(
                Data(),
                forType: NSPasteboard.PasteboardType(ClipboardPasteboardType.concealed)
            )
        }
        let readBack = pasteboard.string(forType: .string)
        let matches = readBack == string
        return ClipboardWriteResult(
            newChangeCount: pasteboard.changeCount,
            readBackMatches: matches,
            failed: !ok
        )
    }
}

/// UserDefaults-backed per-device clipboard mode (Decision 6 / S3).
final class UserDefaultsClipboardConsentStore: ClipboardConsentStore {
    private let defaults: UserDefaults
    private let prefix = "duetoo.clipboard.mode."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func mode(for deviceId: Data, record: TrustRecord?) -> ClipboardMode {
        let key = prefix + deviceId.hexString
        guard let raw = defaults.dictionary(forKey: key),
              let modeRaw = raw["mode"] as? Int,
              let mode = ClipboardMode(rawValue: UInt8(modeRaw)),
              let epochRaw = raw["epoch"] as? UInt64
        else { return .off }
        let stamped = TrustEpochStamped(
            value: mode,
            epoch: TrustEpoch(rawValue: epochRaw)
        )
        return stamped.value(for: record) ?? .off
    }

    func setMode(
        _ mode: ClipboardMode,
        for deviceId: Data,
        epoch: TrustEpoch
    ) {
        let key = prefix + deviceId.hexString
        if mode == .off {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(
            ["mode": Int(mode.rawValue), "epoch": epoch.rawValue],
            forKey: key
        )
    }

    func remove(deviceId: Data) {
        defaults.removeObject(forKey: prefix + deviceId.hexString)
    }
}

private extension Data {
    var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
