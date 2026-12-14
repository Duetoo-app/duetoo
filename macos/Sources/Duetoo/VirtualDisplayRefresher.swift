import AppKit
import CoreGraphics
import DuetooCore
import Foundation

/// Keeps compositor dirty regions on a virtual display so ScreenCaptureKit
/// continues to produce Complete frames.
///
/// Places a normal-level window via `NSScreen` matching the CG display ID —
/// never raw `CGDisplayBounds` into `NSWindow` (CG y-down vs AppKit y-up
/// parks the window on the wrong display and Extend SC starves).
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
            "interval=\(interval) cocoaFrame"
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
        win.isOpaque = true
        win.backgroundColor = NSColor(
            calibratedRed: 0.05, green: 0.05, blue: 0.08, alpha: 1
        )
        win.hasShadow = false
        win.level = .normal
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.ignoresMouseEvents = true
        win.alphaValue = 0.35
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
        let colors: [NSColor] = [
            NSColor(calibratedRed: 0.12, green: 0.04, blue: 0.04, alpha: 1),
            NSColor(calibratedRed: 0.04, green: 0.12, blue: 0.04, alpha: 1),
            NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.14, alpha: 1),
            NSColor(calibratedRed: 0.14, green: 0.10, blue: 0.02, alpha: 1)
        ]
        window.backgroundColor = colors[tick % colors.count]
        var frame = window.frame
        frame.origin.x += (tick % 2 == 0) ? 2 : -2
        frame.origin.y += (tick % 4 < 2) ? 1 : -1
        window.setFrame(frame, display: true)
        window.displayIfNeeded()
        // Nudge the compositor with an opacity toggle every few ticks.
        if tick % 8 == 0 {
            window.alphaValue = window.alphaValue > 0.3 ? 0.2 : 0.4
        }
    }

    static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber
            return number?.uint32Value == displayID
        }
    }
}
