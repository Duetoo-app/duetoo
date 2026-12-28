import AppKit
import AVFoundation
import DuetooCore

/// Live camera preview window for Spec 027 (works immediately with current Apple Development signing;
/// pairs with `CMIOExtension` frame sink once paid Apple Developer Program Team ID is active).
@MainActor
final class WebcamPreviewWindowController: NSWindowController, NSWindowDelegate {
    private static let charcoal = NSColor(srgbRed: 16.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0, alpha: 1)
    private static let barSurface = NSColor(srgbRed: 24.0 / 255.0, green: 26.0 / 255.0, blue: 31.0 / 255.0, alpha: 1)
    private static let pillFill = NSColor(srgbRed: 38.0 / 255.0, green: 41.0 / 255.0, blue: 48.0 / 255.0, alpha: 1)
    private static let copper = NSColor(srgbRed: 231.0 / 255.0, green: 161.0 / 255.0, blue: 90.0 / 255.0, alpha: 1)
    private static let hairline = NSColor(white: 1.0, alpha: 0.08)

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let toolbar = NSStackView()
    private let statusLabel = NSTextField(labelWithString: "Live Camera")
    private var torchButton: NSButton?
    private var facing: WebcamFacing = .rear
    private var torchEnabled = false

    var onFlipCamera: ((WebcamFacing) -> Void)?
    var onToggleTorch: ((Bool) -> Void)?
    var onClose: (() -> Void)?

    var sampleBufferLayer: AVSampleBufferDisplayLayer { displayLayer }

    convenience init(deviceName: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 452),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Duetoo Camera — \(deviceName)"
        window.isReleasedWhenClosed = false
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

        let barBg = NSView()
        barBg.translatesAutoresizingMaskIntoConstraints = false
        barBg.wantsLayer = true
        barBg.layer?.backgroundColor = Self.barSurface.cgColor
        root.addSubview(barBg)

        let divider = NSView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true
        divider.layer?.backgroundColor = Self.hairline.cgColor
        barBg.addSubview(divider)

        configureToolbar(in: barBg)
        activateConstraints(root: root, videoHost: videoHost, barBg: barBg, divider: divider)
    }

    private func configureToolbar(in barBg: NSView) {
        toolbar.orientation = .horizontal
        toolbar.alignment = .centerY
        toolbar.spacing = 8
        toolbar.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        toolbar.translatesAutoresizingMaskIntoConstraints = false

        let liveDot = NSView()
        liveDot.translatesAutoresizingMaskIntoConstraints = false
        liveDot.wantsLayer = true
        liveDot.layer?.backgroundColor = NSColor.systemGreen.cgColor
        liveDot.layer?.cornerRadius = 4
        NSLayoutConstraint.activate([
            liveDot.widthAnchor.constraint(equalToConstant: 8),
            liveDot.heightAnchor.constraint(equalToConstant: 8)
        ])

        statusLabel.textColor = NSColor(white: 0.9, alpha: 1)
        statusLabel.font = .systemFont(ofSize: 12, weight: .medium)

        let flipBtn = makePillButton(
            title: "Flip",
            symbol: "camera.rotate.fill",
            tint: .white,
            fill: Self.pillFill,
            action: #selector(tapFlip)
        )
        let torchBtn = makePillButton(
            title: "Torch",
            symbol: "flashlight.off.fill",
            tint: .white,
            fill: Self.pillFill,
            action: #selector(tapTorch)
        )
        torchButton = torchBtn
        let stopBtn = makePillButton(
            title: "Stop",
            symbol: "stop.circle.fill",
            tint: .white,
            fill: NSColor.systemRed.withAlphaComponent(0.85),
            action: #selector(tapStop)
        )

        toolbar.addArrangedSubview(liveDot)
        toolbar.addArrangedSubview(statusLabel)
        toolbar.addArrangedSubview(NSView())
        toolbar.addArrangedSubview(flipBtn)
        toolbar.addArrangedSubview(torchBtn)
        toolbar.addArrangedSubview(stopBtn)
        barBg.addSubview(toolbar)
    }

    private func activateConstraints(
        root: NSView,
        videoHost: NSView,
        barBg: NSView,
        divider: NSView
    ) {
        NSLayoutConstraint.activate([
            videoHost.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            videoHost.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            videoHost.topAnchor.constraint(equalTo: root.topAnchor),
            videoHost.bottomAnchor.constraint(equalTo: barBg.topAnchor),

            barBg.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            barBg.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            barBg.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            barBg.heightAnchor.constraint(equalToConstant: 50),

            divider.leadingAnchor.constraint(equalTo: barBg.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: barBg.trailingAnchor),
            divider.topAnchor.constraint(equalTo: barBg.topAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1),

            toolbar.leadingAnchor.constraint(equalTo: barBg.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: barBg.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: divider.bottomAnchor),
            toolbar.bottomAnchor.constraint(equalTo: barBg.bottomAnchor)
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
        updateTorchAppearance()
        onToggleTorch?(torchEnabled)
    }

    @objc private func tapStop() {
        window?.close()
    }

    private func updateTorchAppearance() {
        guard let btn = torchButton else { return }
        let symbol = torchEnabled ? "flashlight.on.fill" : "flashlight.off.fill"
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Torch")
        btn.layer?.backgroundColor = (torchEnabled ? Self.copper : Self.pillFill).cgColor
        btn.contentTintColor = torchEnabled ? Self.charcoal : .white
    }

    private func makePillButton(
        title: String,
        symbol: String,
        tint: NSColor,
        fill: NSColor,
        action: Selector
    ) -> NSButton {
        let btn = NSButton(title: " \(title)", target: self, action: action)
        btn.isBordered = false
        btn.wantsLayer = true
        btn.layer?.backgroundColor = fill.cgColor
        btn.layer?.cornerRadius = 8
        btn.contentTintColor = tint
        btn.font = .systemFont(ofSize: 12, weight: .semibold)
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        btn.imagePosition = .imageLeading
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.heightAnchor.constraint(equalToConstant: 30),
            btn.widthAnchor.constraint(greaterThanOrEqualToConstant: 82)
        ])
        return btn
    }
}
