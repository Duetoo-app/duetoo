import AppKit
import Foundation
import ScreenCaptureKit

/// Tracks cast viewer window numbers so ScreenCapture can exclude them
/// (Decision 11).
final class CastViewerRegistry: @unchecked Sendable {
    static let shared = CastViewerRegistry()

    private let lock = NSLock()
    private var windowNumbers: [ObjectIdentifier: CGWindowID] = [:]
    private var windowsByID: [ObjectIdentifier: WeakWindow] = [:]
    var onChange: (() -> Void)?

    private struct WeakWindow {
        weak var value: NSWindow?
    }

    private init() {}

    func register(_ window: NSWindow) {
        lock.lock()
        let key = ObjectIdentifier(window)
        windowNumbers[key] = CGWindowID(window.windowNumber)
        windowsByID[key] = WeakWindow(value: window)
        lock.unlock()
        onChange?()
    }

    func unregister(_ window: NSWindow) {
        lock.lock()
        let key = ObjectIdentifier(window)
        windowNumbers.removeValue(forKey: key)
        windowsByID.removeValue(forKey: key)
        lock.unlock()
        onChange?()
    }

    var hasVisibleWindows: Bool {
        lock.lock()
        defer { lock.unlock() }
        return windowsByID.values.contains { $0.value?.isVisible == true }
    }

    var primaryVisibleWindow: NSWindow? {
        lock.lock()
        defer { lock.unlock() }
        return windowsByID.values.compactMap(\.value).first { $0.isVisible }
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
