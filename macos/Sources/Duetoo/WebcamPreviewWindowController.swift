import AppKit
import AVFoundation
import DuetooCore

/// Live camera preview window for Spec 027 (works immediately with current Apple Development signing;
/// pairs with `CMIOExtension` frame sink once paid Apple Developer Program Team ID is active).
@MainActor
final class WebcamPreviewWindowController: NSWindowController, NSWindowDelegate {
    private static let charcoal = NSColor(srgbRed: 16.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0, alpha: 1)

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let toolbar = NSStackView()
    private let statusLabel = NSTextField(labelWithString: "Live Camera")
    private var facing: WebcamFacing = .rear
    private var torchEnabled = false

    var onFlipCamera: ((WebcamFacing) -> Void)?
    var onToggleTorch: ((Bool) -> Void)?
    var onClose: (() -> Void)?

    var sampleBufferLayer: AVSampleBufferDisplayLayer { displayLayer }

    convenience init(deviceName: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 440),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Duetoo Camera — \(deviceName)"
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Self.charcoal
        self.init(window: window)
        window.delegate = self
        setupContent()
    }

    private func setupContent() {
        guard let content = window?.contentView else { return }
        let root = NSView(frame: content.bounds)
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.backgroundColor = Self.charcoal.cgColor
        content.addSubview(root)

        let videoHost = NSView()
        videoHost.translatesAutoresizingMaskIntoConstraints = false
        videoHost.wantsLayer = true
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        videoHost.layer = displayLayer
        root.addSubview(videoHost)

        toolbar.orientation = .horizontal
        toolbar.spacing = 12
        toolbar.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        toolbar.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.textColor = .white
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        let flipBtn = makeButton(title: "Flip Camera", action: #selector(tapFlip))
        let torchBtn = makeButton(title: "Torch", action: #selector(tapTorch))
        let stopBtn = makeButton(title: "Stop", action: #selector(tapStop))
        stopBtn.contentTintColor = .systemRed

        toolbar.addArrangedSubview(statusLabel)
        toolbar.addArrangedSubview(NSView())
        toolbar.addArrangedSubview(flipBtn)
        toolbar.addArrangedSubview(torchBtn)
        toolbar.addArrangedSubview(stopBtn)
        root.addSubview(toolbar)

        NSLayoutConstraint.activate([
            videoHost.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            videoHost.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            videoHost.topAnchor.constraint(equalTo: root.topAnchor),
            videoHost.bottomAnchor.constraint(equalTo: toolbar.topAnchor),

            toolbar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 40)
        ])
    }

    func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    @objc private func tapFlip() {
        facing = facing.toggled
        onFlipCamera?(facing)
    }

    @objc private func tapTorch() {
        torchEnabled.toggle()
        onToggleTorch?(torchEnabled)
    }

    @objc private func tapStop() {
        window?.close()
    }

    private func makeButton(title: String, action: Selector) -> NSButton {
        let btn = NSButton(title: title, target: self, action: action)
        btn.bezelStyle = .rounded
        btn.controlSize = .small
        return btn
    }
}
