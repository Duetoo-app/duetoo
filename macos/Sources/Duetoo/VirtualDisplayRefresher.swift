import AppKit
import CoreGraphics
import DuetooCore
import Foundation

/// Keeps compositor dirty regions on a virtual display so ScreenCaptureKit
/// continues to produce Complete frames.
///
/// Places a nearly invisible 2×2 window via `NSScreen` matching the CG
/// display ID — never raw `CGDisplayBounds` into `NSWindow` (CG y-down vs
/// AppKit y-up parks the window on the wrong display and Extend SC starves).
/// Colored pulsing overlays are forbidden (MatePad showed a visible square).
///
/// Call `start` / `stop` on the main thread.
final class VirtualDisplayRefresher {
    private var window: NSWindow?
    private var timer: Timer?
    private var tick = 0
    private(set) var displayID: CGDirectDisplayID

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    func start() {
        stop()
        guard let screen = Self.screen(for: displayID) else {
            DuetooLog.log(
                "VirtualDisplayRefresher no NSScreen for display=\(displayID)"
            )
            return
        }
        let screenFrame = screen.frame
        self.window = makeRefreshWindow(on: screenFrame)
        let interval = VirtualDisplayRefreshPolicy.tickIntervalSeconds
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.pulse()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        DuetooLog.log(
            "VirtualDisplayRefresher start display=\(displayID) " +
            "screen=\(Int(screenFrame.origin.x)),\(Int(screenFrame.origin.y)) " +
            "\(Int(screenFrame.size.width))x\(Int(screenFrame.size.height)) " +
            "interval=\(interval) cocoaFrame invisibleDirty"
        )
    }

    private func makeRefreshWindow(on screenFrame: NSRect) -> NSWindow {
        let policyFrame = DisplayArrangementPolicy.refreshWindowFrame(
            screenFrame: DisplayArrangementPolicy.Rect(
                x: Int(screenFrame.origin.x),
                y: Int(screenFrame.origin.y),
                width: Int(screenFrame.size.width),
                height: Int(screenFrame.size.height)
            )
        )
        let frame = NSRect(
            x: CGFloat(policyFrame.x),
            y: CGFloat(policyFrame.y),
            width: CGFloat(policyFrame.width),
            height: CGFloat(policyFrame.height)
        )
        let win = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.isReleasedWhenClosed = false
        win.backgroundColor = .black
        win.hasShadow = false
        win.level = .normal
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.ignoresMouseEvents = true
        win.alphaValue = CGFloat(VirtualDisplayRefreshPolicy.refreshMaxAlpha)
        // Pin to the target screen before ordering front.
        win.setFrameOrigin(frame.origin)
        win.orderFrontRegardless()
        return win
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        window?.orderOut(nil)
        window = nil
    }

    private func pulse() {
        guard let window else { return }
        tick += 1
        // Toggle alpha within the invisible band + 1pt nudge — enough to
        // dirty the compositor without a visible color square in VIDF.
        let maxA = VirtualDisplayRefreshPolicy.refreshMaxAlpha
        window.alphaValue = CGFloat(tick % 2 == 0 ? maxA : maxA * 0.5)
        var frame = window.frame
        frame.origin.x += (tick % 2 == 0) ? 1 : -1
        window.setFrame(frame, display: true)
        window.displayIfNeeded()
    }

    static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber
            return number?.uint32Value == displayID
        }
    }
}
