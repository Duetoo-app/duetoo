import AppKit
import CoreImage
import CoreVideo
import Foundation
import ScreenCaptureKit

/// Lightweight in-memory thumbnail cache for the Devices Hub bezel preview.
///
/// Captures scaled-down frames at most once per 500 ms so video encoding is never
/// stalled, and retains the last frame per `deviceId` for the idle-scrim preview.
final class DevicePreviewCache {
    static let shared = DevicePreviewCache()

    private let lock = NSLock()
    private let renderQueue = DispatchQueue(label: "com.dutoo.preview.render", qos: .utility)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var displayFrames: [CGDirectDisplayID: NSImage] = [:]
    private var lastDisplayCaptureAt: [CGDirectDisplayID: TimeInterval] = [:]
    private var deviceFrames: [Data: NSImage] = [:]
    private var lastReverseCastCaptureAt: [Data: TimeInterval] = [:]
    private let throttleInterval: TimeInterval = 0.5
    private let maxThumbnailDimension: CGFloat = 360

    private init() {}

    /// Records a throttled thumbnail from an active Extend/Mirror `CVPixelBuffer`.
    func recordPixelBuffer(_ pixelBuffer: CVPixelBuffer, for displayID: CGDirectDisplayID) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let last = lastDisplayCaptureAt[displayID] ?? 0
        guard now - last >= throttleInterval else {
            lock.unlock()
            return
        }
        lastDisplayCaptureAt[displayID] = now
        lock.unlock()

        let maxDim = maxThumbnailDimension
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0 else { return }
        let scale = min(1.0, maxDim / max(extent.width, extent.height))
        let scaled = scale < 1.0
            ? ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : ciImage

        renderQueue.async { [weak self] in
            guard let self,
                  let cgImage = self.ciContext.createCGImage(scaled, from: scaled.extent)
            else { return }
            let image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
            self.lock.lock()
            self.displayFrames[displayID] = image
            self.lock.unlock()
        }
    }

    /// Captures a throttled thumbnail of an active Reverse Cast viewer window.
    func captureReverseCastWindow(windowNumber: Int, for deviceId: Data) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let last = lastReverseCastCaptureAt[deviceId] ?? 0
        guard now - last >= throttleInterval else {
            lock.unlock()
            return
        }
        lastReverseCastCaptureAt[deviceId] = now
        lock.unlock()

        let maxDim = Int(maxThumbnailDimension)
        Task.detached(priority: .utility) { [weak self] in
            guard let self,
                  let content = try? await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                  ),
                  let window = content.windows.first(where: { Int($0.windowID) == windowNumber })
            else { return }

            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            let width = max(1, Int(window.frame.width))
            let height = max(1, Int(window.frame.height))
            let scale = min(1.0, Double(maxDim) / Double(max(width, height)))
            config.width = max(1, Int((Double(width) * scale).rounded()))
            config.height = max(1, Int((Double(height) * scale).rounded()))
            config.showsCursor = false

            guard let cgImage = try? await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            ) else { return }
            let image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
            self.storeDeviceFrame(image, for: deviceId)
        }
    }

    private func storeDeviceFrame(_ image: NSImage, for deviceId: Data) {
        lock.withLock {
            deviceFrames[deviceId] = image
        }
    }

    /// Returns the best available thumbnail for `deviceId` (live Reverse Cast > live display > cached).
    func thumbnail(
        for deviceId: Data,
        activeDisplayID: CGDirectDisplayID?,
        isReverseCasting: Bool
    ) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        if !isReverseCasting,
           let displayID = activeDisplayID,
           let liveDisplay = displayFrames[displayID] {
            deviceFrames[deviceId] = liveDisplay
            return liveDisplay
        }
        return deviceFrames[deviceId]
    }
}
