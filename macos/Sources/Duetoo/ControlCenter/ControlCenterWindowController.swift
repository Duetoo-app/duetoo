import AppKit
import SwiftUI

/// Manages the native macOS Main Control Center Window.
/// Closing the window hides it (`orderOut`) so Duetoo stays running in the Menubar.
@MainActor
final class ControlCenterWindowController: NSWindowController, NSWindowDelegate {
    let store: ControlCenterStore
    var onVisibilityChanged: (() -> Void)?

    init(appDelegate: AppDelegate) {
        self.store = ControlCenterStore(appDelegate: appDelegate)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 680),
            styleMask: [
                .titled,
                .closable,
                .miniaturizable,
                .resizable,
                .fullSizeContentView
            ],
            backing: .buffered,
            defer: false
        )
        window.title = "Duetoo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(
            srgbRed: 16.0 / 255.0,
            green: 17.0 / 255.0,
            blue: 20.0 / 255.0,
            alpha: 1.0
        )
        window.minSize = NSSize(width: 960, height: 620)
        window.isReleasedWhenClosed = false
        window.center()

        let rootView = ControlCenterRootView(store: store)
        window.contentViewController = NSHostingController(rootView: rootView)

        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        store.startLiveUpdates()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        onVisibilityChanged?()
        NSApp.activate(ignoringOtherApps: true)
    }

    func refresh() {
        store.refresh()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        store.stopLiveUpdates()
        sender.orderOut(nil)
        onVisibilityChanged?()
        return false
    }
}
