import AppKit
import Foundation
import ScreenCaptureKit

/// Tracks cast viewer window numbers so ScreenCapture can exclude them
/// (Decision 11).
final class CastViewerRegistry: @unchecked Sendable {
    static let shared = CastViewerRegistry()

    private let lock = NSLock()
    private var windowNumbers: [ObjectIdentifier: CGWindowID] = [:]
    var onChange: (() -> Void)?

    private init() {}

    func register(_ window: NSWindow) {
        lock.lock()
        windowNumbers[ObjectIdentifier(window)] = CGWindowID(window.windowNumber)
        lock.unlock()
        onChange?()
    }

    func unregister(_ window: NSWindow) {
        lock.lock()
        windowNumbers.removeValue(forKey: ObjectIdentifier(window))
        lock.unlock()
        onChange?()
    }

    var trackedWindowNumbers: Set<CGWindowID> {
        lock.lock()
        defer { lock.unlock() }
        return Set(windowNumbers.values)
    }

    /// Resolve SCWindows to exclude from a shareable-content snapshot.
    func scWindows(from content: SCShareableContent) -> [SCWindow] {
        let tracked = trackedWindowNumbers
        guard !tracked.isEmpty else { return [] }
        return content.windows.filter { tracked.contains($0.windowID) }
    }
}
