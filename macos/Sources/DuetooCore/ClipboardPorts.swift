import Foundation

/// Result of writing text to the local pasteboard / clipboard.
public struct ClipboardWriteResult: Equatable, Sendable {
    public var newChangeCount: Int?
    public var readBackMatches: Bool
    public var failed: Bool

    public init(
        newChangeCount: Int? = nil,
        readBackMatches: Bool = true,
        failed: Bool = false
    ) {
        self.newChangeCount = newChangeCount
        self.readBackMatches = readBackMatches
        self.failed = failed
    }

    public static let failed = ClipboardWriteResult(
        readBackMatches: false,
        failed: true
    )
}

/// Mac pasteboard port (adapters wrap `NSPasteboard`).
public protocol PasteboardPort: AnyObject {
    var changeCount: Int { get }
    func typeSnapshot() -> PasteboardTypeSnapshot
    func readString() -> Data?
    func readDuetooMarker() -> Data?
    func write(
        text: Data,
        clipId: UInt64,
        concealed: Bool
    ) -> ClipboardWriteResult
}

/// Fake pasteboard for Core tests.
public final class FakePasteboard: PasteboardPort {
    public var changeCount: Int = 0
    public var types: Set<String> = [ClipboardPasteboardType.utf8PlainText]
    public var stringData: Data?
    public var sourceBundleId: String?
    public var marker: Data?
    public var blocked = false
    // swiftlint:disable:next large_tuple
    public var writes: [(Data, UInt64, Bool)] = []

    public init() {}

    public func typeSnapshot() -> PasteboardTypeSnapshot {
        PasteboardTypeSnapshot(types: types, sourceBundleId: sourceBundleId)
    }

    public func readString() -> Data? {
        if blocked { return nil }
        return stringData
    }

    public func readDuetooMarker() -> Data? { marker }

    public func write(
        text: Data,
        clipId: UInt64,
        concealed: Bool
    ) -> ClipboardWriteResult {
        if blocked { return .failed }
        writes.append((text, clipId, concealed))
        changeCount += 1
        stringData = text
        types = [ClipboardPasteboardType.utf8PlainText, ClipboardPasteboardType.duetooClip]
        if concealed {
            types.insert(ClipboardPasteboardType.concealed)
        }
        var markerData = Data()
        markerData.appendBigEndian(clipId)
        marker = markerData
        return ClipboardWriteResult(
            newChangeCount: changeCount,
            readBackMatches: true
        )
    }

    public func simulateExternalCopy(_ text: Data, types: Set<String>? = nil) {
        changeCount += 1
        stringData = text
        self.types = types ?? [ClipboardPasteboardType.utf8PlainText]
        marker = nil
        sourceBundleId = nil
    }
}
