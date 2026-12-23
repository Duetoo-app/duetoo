import AppKit
import AVFoundation
import DuetooCore

// swiftlint:disable file_length type_body_length
/// Reverse-cast viewer window with Spec 025 interactive mouse/keyboard/nav input.
@MainActor
final class CastViewerWindowController: NSWindowController, NSWindowDelegate {
    private static let charcoal = NSColor(srgbRed: 16.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0, alpha: 1)
    private static let hairline = NSColor.white.withAlphaComponent(0.08)
    private static let headerHeight: CGFloat = 34
    private static let dockedBarHeight: CGFloat = 38

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let headerBar = NSView()
    private let headerTitleLabel = NSTextField(labelWithString: "")
    private let dockedNavBar = NSView()
    private let navStack = NSStackView()
    private let enhancedBanner = NSStackView()
    private let typingHintBanner = NSStackView()
    private var typingHintHideWorkItem: DispatchWorkItem?
    private var pinButton: CastViewerChromeButton?
    private var rotateButton: CastViewerChromeButton?
    private var backButton: CastViewerChromeButton?
    private var homeButton: CastViewerChromeButton?
    private var recentsButton: CastViewerChromeButton?
    private var isAlwaysOnTop = false
    private var hostView: InteractiveLayerHostView?
    private var streamWidth: Double = 0
    private var streamHeight: Double = 0
    private var controlState = CastControlState(mode: .off, reason: .castInactive)
    private var dragging = false
    private var lastMoveSentMs: UInt32 = 0
    private var deviceName: String = "Device"

    var onClose: (() -> Void)?
    var onPointerEvent: ((CastPointerEvent) -> Void)?
    var onKeyEvent: ((CastKeyEvent) -> Void)?
    var onNavAction: ((CastNavAction) -> Void)?
    var onEnableEnhanced: (() -> Void)?
    var onDismissEnhanced: (() -> Void)?

    convenience init(deviceName: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Duetoo — \(deviceName)"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Self.charcoal
        window.collectionBehavior = [.fullScreenPrimary]
        self.init(window: window)
        self.deviceName = deviceName
        window.delegate = self
        setupContent()
        CastViewerRegistry.shared.register(window)
    }

    private func setupContent() {
        guard let content = window?.contentView else { return }
        let root = NSView(frame: content.bounds)
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.backgroundColor = Self.charcoal.cgColor
        content.addSubview(root)

        setupHeaderBar(in: root)
        setupVideoHost(in: root)
        setupDockedNavBar(in: root)
        setupEnhancedBanner(in: root)
        setupTypingHintBanner(in: root)

        let headerHairline = makeHairlineView(in: root)
        let footerHairline = makeHairlineView(in: root)

        guard let host = hostView else { return }
        NSLayoutConstraint.activate([
            headerBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            headerBar.topAnchor.constraint(equalTo: root.topAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            headerHairline.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            headerHairline.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            headerHairline.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            headerHairline.heightAnchor.constraint(equalToConstant: 1),

            host.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            host.topAnchor.constraint(equalTo: headerHairline.bottomAnchor),
            host.bottomAnchor.constraint(equalTo: footerHairline.topAnchor),

            footerHairline.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            footerHairline.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            footerHairline.heightAnchor.constraint(equalToConstant: 1),

            dockedNavBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            dockedNavBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            dockedNavBar.topAnchor.constraint(equalTo: footerHairline.bottomAnchor),
            dockedNavBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            dockedNavBar.heightAnchor.constraint(equalToConstant: Self.dockedBarHeight),

            enhancedBanner.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            enhancedBanner.topAnchor.constraint(equalTo: host.topAnchor, constant: 10),

            typingHintBanner.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            typingHintBanner.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -10),
            typingHintBanner.widthAnchor.constraint(lessThanOrEqualTo: host.widthAnchor, constant: -24)
        ])
    }

    private func makeHairlineView(in root: NSView) -> NSView {
        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        line.wantsLayer = true
        line.layer?.backgroundColor = Self.hairline.cgColor
        root.addSubview(line)
        return line
    }

    private func setupHeaderBar(in root: NSView) {
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = Self.charcoal.cgColor
        root.addSubview(headerBar)

        headerTitleLabel.stringValue = deviceName
        headerTitleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        headerTitleLabel.textColor = CastViewerChromeButton.cream
        headerTitleLabel.lineBreakMode = .byTruncatingTail
        headerTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerTitleLabel)

        let pin = CastViewerChromeButton(
            symbolName: "pin",
            accessibilityLabel: "Pin Always on Top",
            target: self,
            action: #selector(tapTogglePin),
            pointSize: 11.5
        )
        let rotate = CastViewerChromeButton(
            symbolName: "rotate.right",
            accessibilityLabel: "Rotate / Fit View",
            target: self,
            action: #selector(tapRotate),
            pointSize: 11.5
        )
        pin.translatesAutoresizingMaskIntoConstraints = false
        rotate.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(pin)
        headerBar.addSubview(rotate)
        self.pinButton = pin
        self.rotateButton = rotate

        NSLayoutConstraint.activate([
            headerTitleLabel.centerXAnchor.constraint(equalTo: headerBar.centerXAnchor),
            headerTitleLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            rotate.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -10),
            rotate.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            rotate.widthAnchor.constraint(equalToConstant: 24),
            rotate.heightAnchor.constraint(equalToConstant: 22),
            pin.trailingAnchor.constraint(equalTo: rotate.leadingAnchor, constant: -4),
            pin.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),
            pin.widthAnchor.constraint(equalToConstant: 24),
            pin.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    private func setupVideoHost(in root: NSView) {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        let host = InteractiveLayerHostView(layer: displayLayer)
        host.translatesAutoresizingMaskIntoConstraints = false
        host.onMouseDown = { [weak self] point in self?.handleMouseDown(at: point) }
        host.onMouseDragged = { [weak self] point in self?.handleMouseDragged(at: point) }
        host.onMouseUp = { [weak self] point in self?.handleMouseUp(at: point) }
        host.onScroll = { [weak self] point, dx, dy in self?.handleScroll(at: point, dx: dx, dy: dy) }
        host.onKeyDown = { [weak self] event in self?.handleKey(event) }
        root.addSubview(host)
        self.hostView = host
    }

    private func setupDockedNavBar(in root: NSView) {
        dockedNavBar.translatesAutoresizingMaskIntoConstraints = false
        dockedNavBar.wantsLayer = true
        dockedNavBar.layer?.backgroundColor = Self.charcoal.cgColor
        root.addSubview(dockedNavBar)

        navStack.orientation = .horizontal
        navStack.distribution = .equalSpacing
        navStack.alignment = .centerY
        navStack.spacing = 42
        navStack.translatesAutoresizingMaskIntoConstraints = false

        let recents = CastViewerChromeButton(
            symbolName: "square",
            accessibilityLabel: "Recents",
            target: self,
            action: #selector(tapRecents),
            pointSize: 12.5
        )
        let home = CastViewerChromeButton(
            symbolName: "circle",
            accessibilityLabel: "Home",
            target: self,
            action: #selector(tapHome),
            pointSize: 13
        )
        let back = CastViewerChromeButton(
            symbolName: "chevron.left",
            accessibilityLabel: "Back",
            target: self,
            action: #selector(tapBack),
            pointSize: 13
        )
        for btn in [recents, home, back] {
            btn.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                btn.widthAnchor.constraint(equalToConstant: 40),
                btn.heightAnchor.constraint(equalToConstant: 26)
            ])
            navStack.addArrangedSubview(btn)
        }
        self.recentsButton = recents
        self.homeButton = home
        self.backButton = back

        dockedNavBar.addSubview(navStack)
        NSLayoutConstraint.activate([
            navStack.centerXAnchor.constraint(equalTo: dockedNavBar.centerXAnchor),
            navStack.centerYAnchor.constraint(equalTo: dockedNavBar.centerYAnchor)
        ])
    }

    @objc private func tapTogglePin() {
        toggleAlwaysOnTop()
    }

    @objc private func tapRotate() {
        rotateAndFit()
    }

    func toggleAlwaysOnTop() {
        isAlwaysOnTop.toggle()
        window?.level = isAlwaysOnTop ? .floating : .normal
        pinButton?.isCopperActive = isAlwaysOnTop
        pinButton?.setSymbol(isAlwaysOnTop ? "pin.fill" : "pin", pointSize: 11.5)
    }

    func fitWindow() {
        guard streamWidth > 0, streamHeight > 0 else { return }
        applyLayout(streamWidth: Int(streamWidth), streamHeight: Int(streamHeight))
    }

    func rotateAndFit() {
        guard streamWidth > 0, streamHeight > 0 else { return }
        applyLayout(streamWidth: Int(streamHeight), streamHeight: Int(streamWidth))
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

    private func setupTypingHintBanner(in root: NSView) {
        typingHintBanner.orientation = .horizontal
        typingHintBanner.spacing = 8
        typingHintBanner.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 10)
        typingHintBanner.translatesAutoresizingMaskIntoConstraints = false
        typingHintBanner.wantsLayer = true
        typingHintBanner.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.84).cgColor
        typingHintBanner.layer?.cornerRadius = 12
        typingHintBanner.isHidden = true

        let label = NSTextField(
            wrappingLabelWithString: "Enable Developer Mode (USB Debugging) for Enhanced Mode " +
                "to type from your Mac keyboard."
        )
        label.textColor = .white
        label.font = .systemFont(ofSize: 11.5, weight: .regular)
        let closeBtn = makeNavButton(title: "✕", action: #selector(tapDismissTypingHint))
        typingHintBanner.addArrangedSubview(label)
        typingHintBanner.addArrangedSubview(closeBtn)
        root.addSubview(typingHintBanner)
    }

    @objc private func tapDismissTypingHint() {
        typingHintHideWorkItem?.cancel()
        typingHintBanner.isHidden = true
    }

    private func showTypingRequiresEnhancedHint() {
        typingHintBanner.isHidden = false
        typingHintHideWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.typingHintBanner.isHidden = true
        }
        typingHintHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: work)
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
        let suffix = text.isEmpty || text == "Live" ? "" : " · \(text)"
        headerTitleLabel.stringValue = "\(deviceName)\(suffix)"
    }

    func setControlState(_ state: CastControlState) {
        controlState = state
        let interactive = state.mode.isInteractive
        backButton?.isEnabled = interactive
        homeButton?.isEnabled = interactive
        recentsButton?.isEnabled = interactive
        if !interactive {
            dragging = false
        }
        if state.mode == .enhanced {
            tapDismissTypingHint()
        }
    }

    func applyLayout(streamWidth: Int, streamHeight: Int) {
        self.streamWidth = Double(max(1, streamWidth))
        self.streamHeight = Double(max(1, streamHeight))
        guard let window,
              let screen = window.screen ?? NSScreen.main
        else { return }
        let chromeHeight = Double(Self.headerHeight + Self.dockedBarHeight + 2)
        let visible = screen.visibleFrame
        let availHeight = max(200, visible.size.height - chromeHeight)
        let layoutScreen = CastViewerLayout.Screen(
            visible: .init(
                x: visible.origin.x,
                y: visible.origin.y,
                width: visible.size.width,
                height: availHeight
            ),
            backingScale: screen.backingScaleFactor
        )
        let frame = CastViewerLayout.initialFrame(
            streamWidth: streamWidth,
            streamHeight: streamHeight,
            screen: layoutScreen
        )
        let totalWidth = frame.width
        let totalHeight = frame.height + chromeHeight
        let originY = max(visible.origin.y, visible.origin.y + (visible.size.height - totalHeight) / 2)
        window.setFrame(
            NSRect(x: frame.x, y: originY, width: totalWidth, height: totalHeight),
            display: true,
            animate: true
        )
        window.contentAspectRatio = NSSize(
            width: max(1, totalWidth),
            height: max(1, totalHeight)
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
        typingHintHideWorkItem?.cancel()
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
        lastMoveSentMs = nowMs()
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
        let now = nowMs()
        if now &- lastMoveSentMs < 16 { return }
        lastMoveSentMs = now
        onPointerEvent?(
            CastPointerEvent(
                action: .move,
                normX: mapped.normX,
                normY: mapped.normY,
                deltaX: 0,
                deltaY: 0,
                timestampMs: now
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
        let isLogical = mapLogicalKey(event.keyCode) != nil
        let isPrintable = (event.characters?.isEmpty == false)
            && !event.modifierFlags.contains(.command)
            && !event.modifierFlags.contains(.control)
        if controlState.mode == .standard && (isLogical || isPrintable) {
            showTypingRequiresEnhancedHint()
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
