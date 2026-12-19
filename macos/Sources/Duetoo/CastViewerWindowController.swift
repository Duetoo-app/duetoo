import AppKit
import AVFoundation
import DuetooCore

/// View-only reverse-cast window (Spec 024 §3.7.3). Adapter, not gated.
@MainActor
final class CastViewerWindowController: NSWindowController, NSWindowDelegate {
    private let displayLayer = AVSampleBufferDisplayLayer()
    private let statusLabel = NSTextField(labelWithString: "Waiting…")
    private let badgeLabel = NSTextField(labelWithString: "View only")
    var onClose: (() -> Void)?

    convenience init(deviceName: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 640),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(deviceName) — screen"
        window.collectionBehavior = [.fullScreenPrimary]
        self.init(window: window)
        window.delegate = self
        setupContent()
        CastViewerRegistry.shared.register(window)
    }

    private func setupContent() {
        guard let content = window?.contentView else { return }
        let root = NSView(frame: content.bounds)
        root.autoresizingMask = [.width, .height]
        content.addSubview(root)

        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        let host = LayerHostView(layer: displayLayer)
        host.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(host)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textColor = .secondaryLabelColor
        root.addSubview(statusLabel)

        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.textColor = .tertiaryLabelColor
        root.addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            host.topAnchor.constraint(equalTo: root.topAnchor),
            host.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            statusLabel.leadingAnchor.constraint(
                equalTo: root.leadingAnchor, constant: 12
            ),
            statusLabel.bottomAnchor.constraint(
                equalTo: root.bottomAnchor, constant: -12
            ),
            badgeLabel.trailingAnchor.constraint(
                equalTo: root.trailingAnchor, constant: -12
            ),
            badgeLabel.bottomAnchor.constraint(
                equalTo: root.bottomAnchor, constant: -12
            )
        ])
    }

    func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    func applyLayout(streamWidth: Int, streamHeight: Int) {
        guard let window,
              let screen = window.screen ?? NSScreen.main
        else { return }
        let visible = screen.visibleFrame
        let layoutScreen = CastViewerLayout.Screen(
            visible: .init(
                x: visible.origin.x,
                y: visible.origin.y,
                width: visible.size.width,
                height: visible.size.height
            ),
            backingScale: screen.backingScaleFactor
        )
        let frame = CastViewerLayout.initialFrame(
            streamWidth: streamWidth,
            streamHeight: streamHeight,
            screen: layoutScreen
        )
        window.setFrame(
            NSRect(
                x: frame.x, y: frame.y, width: frame.width, height: frame.height
            ),
            display: true,
            animate: true
        )
        window.contentAspectRatio = NSSize(
            width: max(1, streamWidth),
            height: max(1, streamHeight)
        )
        displayLayer.contentsScale = screen.backingScaleFactor
    }

    var sampleBufferLayer: AVSampleBufferDisplayLayer { displayLayer }

    func windowWillClose(_ notification: Notification) {
        if let window {
            CastViewerRegistry.shared.unregister(window)
        }
        onClose?()
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), event.characters == "w" {
            window?.close()
            return
        }
        super.keyDown(with: event)
    }
}

private final class LayerHostView: NSView {
    init(layer: CALayer) {
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layer = layer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
