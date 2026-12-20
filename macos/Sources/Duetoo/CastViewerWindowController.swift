import AppKit
import AVFoundation
import DuetooCore

// swiftlint:disable type_body_length
/// Reverse-cast viewer window with Spec 025 interactive mouse/keyboard/nav input.
@MainActor
final class CastViewerWindowController: NSWindowController, NSWindowDelegate {
    private let displayLayer = AVSampleBufferDisplayLayer()
    private let statusLabel = NSTextField(labelWithString: "Waiting…")
    private let badgeLabel = NSTextField(labelWithString: "View only")
    private let navToolbar = NSStackView()
    private let enhancedBanner = NSStackView()
    private var hostView: InteractiveLayerHostView?
    private var streamWidth: Double = 0
    private var streamHeight: Double = 0
    private var controlState = CastControlState(mode: .off, reason: .castInactive)
    private var dragging = false

    var onClose: (() -> Void)?
    var onPointerEvent: ((CastPointerEvent) -> Void)?
    var onKeyEvent: ((CastKeyEvent) -> Void)?
    var onNavAction: ((CastNavAction) -> Void)?
    var onEnableEnhanced: (() -> Void)?
    var onDismissEnhanced: (() -> Void)?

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
        let host = InteractiveLayerHostView(layer: displayLayer)
        host.translatesAutoresizingMaskIntoConstraints = false
        host.onMouseDown = { [weak self] point in self?.handleMouseDown(at: point) }
        host.onMouseDragged = { [weak self] point in self?.handleMouseDragged(at: point) }
        host.onMouseUp = { [weak self] point in self?.handleMouseUp(at: point) }
        host.onScroll = { [weak self] point, dx, dy in self?.handleScroll(at: point, dx: dx, dy: dy) }
        host.onKeyDown = { [weak self] event in self?.handleKey(event) }
        host.onHoverChanged = { [weak self] hovered in self?.updateToolbarVisibility(hovered: hovered) }
        root.addSubview(host)
        self.hostView = host

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textColor = .secondaryLabelColor
        root.addSubview(statusLabel)

        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.textColor = .tertiaryLabelColor
        root.addSubview(badgeLabel)

        setupNavToolbar(in: root)
        setupEnhancedBanner(in: root)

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
            ),
            navToolbar.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            navToolbar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),
            enhancedBanner.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            enhancedBanner.topAnchor.constraint(equalTo: root.topAnchor, constant: 10)
        ])
    }

    private func setupNavToolbar(in root: NSView) {
        navToolbar.orientation = .horizontal
        navToolbar.spacing = 8
        navToolbar.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        navToolbar.translatesAutoresizingMaskIntoConstraints = false
        navToolbar.wantsLayer = true
        navToolbar.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        navToolbar.layer?.cornerRadius = 12
        navToolbar.isHidden = true

        let back = makeNavButton(title: "◀ Back", action: #selector(tapBack))
        let home = makeNavButton(title: "● Home", action: #selector(tapHome))
        let recents = makeNavButton(title: "■ Recents", action: #selector(tapRecents))
        navToolbar.addArrangedSubview(back)
        navToolbar.addArrangedSubview(home)
        navToolbar.addArrangedSubview(recents)
        root.addSubview(navToolbar)
    }

    private func makeNavButton(title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .inline
        button.isBordered = false
        button.contentTintColor = .white
        button.font = .systemFont(ofSize: 12, weight: .medium)
        return button
    }

    @objc private func tapBack() {
        onNavAction?(CastNavAction(action: .back))
    }

    @objc private func tapHome() {
        onNavAction?(CastNavAction(action: .home))
    }

    @objc private func tapRecents() {
        onNavAction?(CastNavAction(action: .recents))
    }

    private func setupEnhancedBanner(in root: NSView) {
        enhancedBanner.orientation = .horizontal
        enhancedBanner.spacing = 8
        enhancedBanner.edgeInsets = NSEdgeInsets(top: 5, left: 12, bottom: 5, right: 10)
        enhancedBanner.translatesAutoresizingMaskIntoConstraints = false
        enhancedBanner.wantsLayer = true
        enhancedBanner.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        enhancedBanner.layer?.cornerRadius = 12
        enhancedBanner.isHidden = true

        let label = NSTextField(labelWithString: "Developer Mode detected — faster control available")
        label.textColor = .white
        label.font = .systemFont(ofSize: 12, weight: .regular)
        let enableBtn = makeNavButton(title: "Enable", action: #selector(tapEnableEnhanced))
        enableBtn.contentTintColor = .systemOrange
        let closeBtn = makeNavButton(title: "✕", action: #selector(tapDismissEnhanced))
        enhancedBanner.addArrangedSubview(label)
        enhancedBanner.addArrangedSubview(enableBtn)
        enhancedBanner.addArrangedSubview(closeBtn)
        root.addSubview(enhancedBanner)
    }

    @objc private func tapEnableEnhanced() {
        enhancedBanner.isHidden = true
        onEnableEnhanced?()
    }

    @objc private func tapDismissEnhanced() {
        enhancedBanner.isHidden = true
        onDismissEnhanced?()
    }

    func setEnhancedOfferVisible(_ visible: Bool) {
        enhancedBanner.isHidden = !visible
    }

    func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    func setControlState(_ state: CastControlState) {
        controlState = state
        switch state.mode {
        case .off:
            badgeLabel.stringValue = "View only"
        case .needsPermission:
            badgeLabel.stringValue = "View only — Enable control on device"
        case .standard:
            badgeLabel.stringValue = "Control"
        case .enhanced:
            badgeLabel.stringValue = "Enhanced control"
        }
        if !state.mode.isInteractive {
            dragging = false
            navToolbar.isHidden = true
        }
    }

    private func updateToolbarVisibility(hovered: Bool) {
        navToolbar.isHidden = !(hovered && controlState.mode.isInteractive)
    }

    func applyLayout(streamWidth: Int, streamHeight: Int) {
        self.streamWidth = Double(max(1, streamWidth))
        self.streamHeight = Double(max(1, streamHeight))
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

    func windowDidResignKey(_ notification: Notification) {
        if dragging {
            dragging = false
            onPointerEvent?(
                CastPointerEvent(
                    action: .cancel,
                    normX: 0,
                    normY: 0,
                    deltaX: 0,
                    deltaY: 0,
                    timestampMs: nowMs()
                )
            )
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let window {
            CastViewerRegistry.shared.unregister(window)
        }
        onClose?()
    }

    override func keyDown(with event: NSEvent) {
        handleKey(event)
    }

    private func handleMouseDown(at point: NSPoint) {
        guard controlState.mode.isInteractive,
              let mapped = mapPoint(point, clamp: false)
        else { return }
        dragging = true
        window?.makeFirstResponder(hostView)
        onPointerEvent?(
            CastPointerEvent(
                action: .down,
                normX: mapped.normX,
                normY: mapped.normY,
                deltaX: 0,
                deltaY: 0,
                timestampMs: nowMs()
            )
        )
    }

    private func handleMouseDragged(at point: NSPoint) {
        guard dragging,
              controlState.mode.isInteractive,
              let mapped = mapPoint(point, clamp: true)
        else { return }
        onPointerEvent?(
            CastPointerEvent(
                action: .move,
                normX: mapped.normX,
                normY: mapped.normY,
                deltaX: 0,
                deltaY: 0,
                timestampMs: nowMs()
            )
        )
    }

    private func handleMouseUp(at point: NSPoint) {
        guard dragging,
              controlState.mode.isInteractive,
              let mapped = mapPoint(point, clamp: true)
        else { return }
        dragging = false
        onPointerEvent?(
            CastPointerEvent(
                action: .up,
                normX: mapped.normX,
                normY: mapped.normY,
                deltaX: 0,
                deltaY: 0,
                timestampMs: nowMs()
            )
        )
    }

    private func handleScroll(at point: NSPoint, dx: CGFloat, dy: CGFloat) {
        guard controlState.mode.isInteractive,
              let mapped = mapPoint(point, clamp: true)
        else { return }
        let clampedX = Int16(max(-1000, min(1000, Int(dx.rounded()))))
        let clampedY = Int16(max(-1000, min(1000, Int(dy.rounded()))))
        if clampedX == 0 && clampedY == 0 { return }
        onPointerEvent?(
            CastPointerEvent(
                action: .scroll,
                normX: mapped.normX,
                normY: mapped.normY,
                deltaX: clampedX,
                deltaY: clampedY,
                timestampMs: nowMs()
            )
        )
    }

    private func handleKey(_ event: NSEvent) {
        if event.modifierFlags.contains(.command), event.characters == "w" {
            window?.close()
            return
        }
        guard controlState.mode.isInteractive else { return }
        if event.keyCode == 53 {
            onNavAction?(CastNavAction(action: .back))
            return
        }
        if let logical = mapLogicalKey(event.keyCode) {
            onKeyEvent?(
                CastKeyEvent(
                    action: .down,
                    logicalKey: logical,
                    modifiers: 0,
                    text: ""
                )
            )
            return
        }
        if let chars = event.characters, !chars.isEmpty,
           !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.control) {
            onKeyEvent?(
                CastKeyEvent(
                    action: .text,
                    logicalKey: .none,
                    modifiers: 0,
                    text: chars
                )
            )
        }
    }

    private func mapLogicalKey(_ keyCode: UInt16) -> ReverseCastLogicalKey? {
        switch keyCode {
        case 36, 76: return .enter
        case 51: return .backspace
        case 48: return .tab
        case 117: return .deleteForward
        case 126: return .arrowUp
        case 125: return .arrowDown
        case 123: return .arrowLeft
        case 124: return .arrowRight
        default: return nil
        }
    }

    private func mapPoint(_ point: NSPoint, clamp: Bool) -> CastInputMapper.Point? {
        guard let bounds = hostView?.bounds else { return nil }
        return CastInputMapper.map(
            viewX: Double(point.x),
            viewY: Double(point.y),
            viewWidth: Double(bounds.width),
            viewHeight: Double(bounds.height),
            streamWidth: streamWidth,
            streamHeight: streamHeight,
            clampToBounds: clamp
        )
    }

    private func nowMs() -> UInt32 {
        UInt32(truncatingIfNeeded: DispatchTime.now().uptimeNanoseconds / 1_000_000)
    }
}
// swiftlint:enable type_body_length

private final class InteractiveLayerHostView: NSView {
    var onMouseDown: ((NSPoint) -> Void)?
    var onMouseDragged: ((NSPoint) -> Void)?
    var onMouseUp: ((NSPoint) -> Void)?
    var onScroll: ((NSPoint, CGFloat, CGFloat) -> Void)?
    var onKeyDown: ((NSEvent) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    init(layer: CALayer) {
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layer = layer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?(convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseDragged?(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        onMouseUp?(convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        onScroll?(
            convert(event.locationInWindow, from: nil),
            event.scrollingDeltaX,
            event.scrollingDeltaY
        )
    }

    override func keyDown(with event: NSEvent) {
        onKeyDown?(event)
    }
}
