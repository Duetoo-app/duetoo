import AppKit
import AVFoundation
import DuetooCore

// swiftlint:disable file_length type_body_length
/// Reverse-cast viewer window with floating borderless chrome, auto-hiding
/// header/nav bars, drag-and-drop File Drop support, and Spec 025 input routing.
@MainActor
final class CastViewerWindowController: NSWindowController, NSWindowDelegate {
    private static let charcoal = NSColor(srgbRed: 16.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0, alpha: 1)
    private static let hairline = NSColor.white.withAlphaComponent(0.08)
    private static let headerHeight: CGFloat = 30
    private static let dockedBarHeight: CGFloat = 32
    private static let chromeGap: CGFloat = 2
    private static let sidePadding: CGFloat = 14
    private static let cornerRadius: CGFloat = 16
    private static let chromeHideDelay: TimeInterval = 0.35
    private static let transferLingerDuration: TimeInterval = 2.6

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let topHoverStrip = ChromeHoverStripView(allowsWindowDrag: true)
    private let bottomHoverStrip = ChromeHoverStripView(allowsWindowDrag: false)
    private let headerBar = NSView()
    private let headerTitleLabel = NSTextField(labelWithString: "")
    private let dockedNavBar = NSView()
    private let navStack = NSStackView()
    private let transferStack = NSStackView()
    private let transferLabel = NSTextField(labelWithString: "")
    private let transferProgressTrack = NSView()
    private let transferProgressFill = NSView()
    private var transferProgressWidthConstraint: NSLayoutConstraint?
    private let viewportShadowContainer = NSView()
    private let viewportClipContainer = NSView()
    private let dropOverlay = CastDropOverlayView(frame: .zero)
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

    private var isPointerInTopChrome = false
    private var isPointerInBottomChrome = false
    private var isDraggingFile = false
    private var chromeVisible = false
    private var transferBarActive = false
    private var transferBarSticky = false
    private var hideWorkItem: DispatchWorkItem?
    private var transferClearWorkItem: DispatchWorkItem?

    var onClose: (() -> Void)?
    var onPointerEvent: ((CastPointerEvent) -> Void)?
    var onKeyEvent: ((CastKeyEvent) -> Void)?
    var onNavAction: ((CastNavAction) -> Void)?
    var onEnableEnhanced: (() -> Void)?
    var onDismissEnhanced: (() -> Void)?
    var onDropFiles: (([URL]) -> Void)?

    convenience init(deviceName: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 376, height: 740),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Duetoo — \(deviceName)"
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.collectionBehavior = [.fullScreenPrimary]
        self.init(window: window)
        self.deviceName = deviceName
        window.delegate = self
        setupContent()
        applyChromeVisibility(visible: false, animated: false)
        CastViewerRegistry.shared.register(window)
    }

    private func setupContent() {
        guard let content = window?.contentView else { return }
        // Root view stays completely transparent so side shadow margins pass clicks through.
        let root = NSView(frame: content.bounds)
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        content.addSubview(root)

        setupTopHoverAndHeader(in: root)
        setupViewport(in: root)
        setupBottomHoverAndNav(in: root)
        setupEnhancedBanner(in: root)
        setupTypingHintBanner(in: root)
        activateChromeConstraints(in: root)
    }

    private func activateChromeConstraints(in root: NSView) {
        NSLayoutConstraint.activate([
            topHoverStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            topHoverStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            topHoverStrip.topAnchor.constraint(equalTo: root.topAnchor),
            topHoverStrip.heightAnchor.constraint(equalToConstant: Self.headerHeight),

            headerBar.leadingAnchor.constraint(equalTo: topHoverStrip.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: topHoverStrip.trailingAnchor),
            headerBar.topAnchor.constraint(equalTo: topHoverStrip.topAnchor),
            headerBar.bottomAnchor.constraint(equalTo: topHoverStrip.bottomAnchor),

            viewportShadowContainer.leadingAnchor.constraint(
                equalTo: root.leadingAnchor, constant: Self.sidePadding
            ),
            viewportShadowContainer.trailingAnchor.constraint(
                equalTo: root.trailingAnchor, constant: -Self.sidePadding
            ),
            viewportShadowContainer.topAnchor.constraint(
                equalTo: topHoverStrip.bottomAnchor, constant: Self.chromeGap
            ),
            viewportShadowContainer.bottomAnchor.constraint(
                equalTo: bottomHoverStrip.topAnchor, constant: -Self.chromeGap
            ),

            bottomHoverStrip.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.sidePadding),
            bottomHoverStrip.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.sidePadding),
            bottomHoverStrip.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            bottomHoverStrip.heightAnchor.constraint(equalToConstant: Self.dockedBarHeight),

            dockedNavBar.leadingAnchor.constraint(equalTo: bottomHoverStrip.leadingAnchor),
            dockedNavBar.trailingAnchor.constraint(equalTo: bottomHoverStrip.trailingAnchor),
            dockedNavBar.topAnchor.constraint(equalTo: bottomHoverStrip.topAnchor),
            dockedNavBar.bottomAnchor.constraint(equalTo: bottomHoverStrip.bottomAnchor),

            enhancedBanner.centerXAnchor.constraint(equalTo: viewportClipContainer.centerXAnchor),
            enhancedBanner.topAnchor.constraint(equalTo: viewportClipContainer.topAnchor, constant: 10),

            typingHintBanner.centerXAnchor.constraint(equalTo: viewportClipContainer.centerXAnchor),
            typingHintBanner.bottomAnchor.constraint(equalTo: viewportClipContainer.bottomAnchor, constant: -10),
            typingHintBanner.widthAnchor.constraint(
                lessThanOrEqualTo: viewportClipContainer.widthAnchor,
                constant: -24
            )
        ])
    }

    private func setupTopHoverAndHeader(in root: NSView) {
        topHoverStrip.translatesAutoresizingMaskIntoConstraints = false
        topHoverStrip.onHoverChanged = { [weak self] hovering in
            self?.handleChromeHover(isTop: true, hovering: hovering)
        }
        root.addSubview(topHoverStrip)

        headerBar.translatesAutoresizingMaskIntoConstraints = false
        headerBar.wantsLayer = true
        headerBar.layer?.backgroundColor = Self.charcoal.withAlphaComponent(0.96).cgColor
        headerBar.layer?.cornerRadius = 8
        headerBar.layer?.borderWidth = 1
        headerBar.layer?.borderColor = Self.hairline.cgColor
        topHoverStrip.addSubview(headerBar)

        headerTitleLabel.stringValue = deviceName
        headerTitleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        headerTitleLabel.textColor = CastViewerChromeButton.cream
        headerTitleLabel.lineBreakMode = .byTruncatingTail
        headerTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(headerTitleLabel)
        setupHeaderButtons()
    }

    private func setupHeaderButtons() {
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
            headerTitleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: headerBar.leadingAnchor, constant: 78),
            headerTitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: pin.leadingAnchor, constant: -6),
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

    private func setupViewport(in root: NSView) {
        viewportShadowContainer.translatesAutoresizingMaskIntoConstraints = false
        viewportShadowContainer.wantsLayer = true
        viewportShadowContainer.layer?.cornerRadius = Self.cornerRadius
        viewportShadowContainer.layer?.masksToBounds = false
        viewportShadowContainer.layer?.shadowColor = NSColor.black.cgColor
        viewportShadowContainer.layer?.shadowOpacity = 0.55
        viewportShadowContainer.layer?.shadowRadius = 14
        viewportShadowContainer.layer?.shadowOffset = CGSize(width: 0, height: -4)
        root.addSubview(viewportShadowContainer)

        viewportClipContainer.translatesAutoresizingMaskIntoConstraints = false
        viewportClipContainer.wantsLayer = true
        viewportClipContainer.layer?.backgroundColor = NSColor.black.cgColor
        viewportClipContainer.layer?.cornerRadius = Self.cornerRadius
        viewportClipContainer.layer?.masksToBounds = true
        viewportClipContainer.layer?.borderWidth = 1
        viewportClipContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        viewportShadowContainer.addSubview(viewportClipContainer)

        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        let host = InteractiveLayerHostView(layer: displayLayer)
        host.translatesAutoresizingMaskIntoConstraints = false
        host.onMouseDown = { [weak self] point in self?.handleMouseDown(at: point) }
        host.onMouseDragged = { [weak self] point in self?.handleMouseDragged(at: point) }
        host.onMouseUp = { [weak self] point in self?.handleMouseUp(at: point) }
        host.onScroll = { [weak self] point, dx, dy in self?.handleScroll(at: point, dx: dx, dy: dy) }
        host.onKeyDown = { [weak self] event in self?.handleKey(event) }
        host.onDragHoverChanged = { [weak self] dragging in self?.setDropOverlayVisible(dragging) }
        host.onDropFileURLs = { [weak self] urls, refusedFolder in
            self?.handleDroppedFiles(urls, refusedFolder: refusedFolder)
        }
        viewportClipContainer.addSubview(host)
        self.hostView = host

        dropOverlay.translatesAutoresizingMaskIntoConstraints = false
        dropOverlay.isHidden = true
        viewportClipContainer.addSubview(dropOverlay)

        NSLayoutConstraint.activate([
            viewportClipContainer.leadingAnchor.constraint(equalTo: viewportShadowContainer.leadingAnchor),
            viewportClipContainer.trailingAnchor.constraint(equalTo: viewportShadowContainer.trailingAnchor),
            viewportClipContainer.topAnchor.constraint(equalTo: viewportShadowContainer.topAnchor),
            viewportClipContainer.bottomAnchor.constraint(equalTo: viewportShadowContainer.bottomAnchor),

            host.leadingAnchor.constraint(equalTo: viewportClipContainer.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: viewportClipContainer.trailingAnchor),
            host.topAnchor.constraint(equalTo: viewportClipContainer.topAnchor),
            host.bottomAnchor.constraint(equalTo: viewportClipContainer.bottomAnchor),

            dropOverlay.leadingAnchor.constraint(equalTo: viewportClipContainer.leadingAnchor),
            dropOverlay.trailingAnchor.constraint(equalTo: viewportClipContainer.trailingAnchor),
            dropOverlay.topAnchor.constraint(equalTo: viewportClipContainer.topAnchor),
            dropOverlay.bottomAnchor.constraint(equalTo: viewportClipContainer.bottomAnchor)
        ])
    }

    private func setupBottomHoverAndNav(in root: NSView) {
        bottomHoverStrip.translatesAutoresizingMaskIntoConstraints = false
        bottomHoverStrip.onHoverChanged = { [weak self] hovering in
            self?.handleChromeHover(isTop: false, hovering: hovering)
        }
        root.addSubview(bottomHoverStrip)

        dockedNavBar.translatesAutoresizingMaskIntoConstraints = false
        dockedNavBar.wantsLayer = true
        dockedNavBar.layer?.backgroundColor = Self.charcoal.withAlphaComponent(0.96).cgColor
        dockedNavBar.layer?.cornerRadius = 8
        dockedNavBar.layer?.borderWidth = 1
        dockedNavBar.layer?.borderColor = Self.hairline.cgColor
        bottomHoverStrip.addSubview(dockedNavBar)

        populateNavStack()
        setupTransferStatusBar()

        dockedNavBar.addSubview(navStack)
        dockedNavBar.addSubview(transferStack)
        NSLayoutConstraint.activate([
            navStack.centerXAnchor.constraint(equalTo: dockedNavBar.centerXAnchor),
            navStack.centerYAnchor.constraint(equalTo: dockedNavBar.centerYAnchor),

            transferStack.leadingAnchor.constraint(equalTo: dockedNavBar.leadingAnchor, constant: 14),
            transferStack.trailingAnchor.constraint(equalTo: dockedNavBar.trailingAnchor, constant: -14),
            transferStack.centerYAnchor.constraint(equalTo: dockedNavBar.centerYAnchor)
        ])
    }

    private func populateNavStack() {
        navStack.orientation = .horizontal
        navStack.distribution = .equalSpacing
        navStack.alignment = .centerY
        navStack.spacing = 42
        navStack.translatesAutoresizingMaskIntoConstraints = false

        let recents = CastViewerChromeButton(
            symbolName: "square", accessibilityLabel: "Recents",
            target: self, action: #selector(tapRecents), pointSize: 12.5
        )
        let home = CastViewerChromeButton(
            symbolName: "circle", accessibilityLabel: "Home",
            target: self, action: #selector(tapHome), pointSize: 13
        )
        let back = CastViewerChromeButton(
            symbolName: "chevron.left", accessibilityLabel: "Back",
            target: self, action: #selector(tapBack), pointSize: 13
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
    }

    private func setupTransferStatusBar() {
        transferStack.orientation = .vertical
        transferStack.alignment = .leading
        transferStack.spacing = 4
        transferStack.translatesAutoresizingMaskIntoConstraints = false
        transferStack.isHidden = true

        transferLabel.font = .systemFont(ofSize: 11, weight: .medium)
        transferLabel.textColor = CastViewerChromeButton.cream
        transferLabel.lineBreakMode = .byTruncatingMiddle
        transferLabel.maximumNumberOfLines = 1
        transferLabel.translatesAutoresizingMaskIntoConstraints = false

        transferProgressTrack.translatesAutoresizingMaskIntoConstraints = false
        transferProgressTrack.wantsLayer = true
        transferProgressTrack.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        transferProgressTrack.layer?.cornerRadius = 1.5

        transferProgressFill.translatesAutoresizingMaskIntoConstraints = false
        transferProgressFill.wantsLayer = true
        transferProgressFill.layer?.backgroundColor = CastViewerChromeButton.copper.cgColor
        transferProgressFill.layer?.cornerRadius = 1.5
        transferProgressTrack.addSubview(transferProgressFill)

        let widthConstraint = transferProgressFill.widthAnchor.constraint(
            equalTo: transferProgressTrack.widthAnchor,
            multiplier: 0.001
        )
        self.transferProgressWidthConstraint = widthConstraint

        transferStack.addArrangedSubview(transferLabel)
        transferStack.addArrangedSubview(transferProgressTrack)

        NSLayoutConstraint.activate([
            transferProgressTrack.heightAnchor.constraint(equalToConstant: 3),
            transferProgressTrack.widthAnchor.constraint(equalTo: transferStack.widthAnchor),
            transferProgressFill.leadingAnchor.constraint(equalTo: transferProgressTrack.leadingAnchor),
            transferProgressFill.topAnchor.constraint(equalTo: transferProgressTrack.topAnchor),
            transferProgressFill.bottomAnchor.constraint(equalTo: transferProgressTrack.bottomAnchor),
            widthConstraint
        ])
    }

    // MARK: - Chrome Auto-Hide

    private func handleChromeHover(isTop: Bool, hovering: Bool) {
        if isTop {
            isPointerInTopChrome = hovering
        } else {
            isPointerInBottomChrome = hovering
        }
        if isPointerInTopChrome || isPointerInBottomChrome {
            hideWorkItem?.cancel()
            hideWorkItem = nil
            applyChromeVisibility(visible: true, animated: true)
        } else {
            scheduleChromeHide()
        }
    }

    private func scheduleChromeHide() {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.isPointerInTopChrome, !self.isPointerInBottomChrome, !self.isDraggingFile else {
                return
            }
            self.applyChromeVisibility(visible: false, animated: true)
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.chromeHideDelay, execute: item)
    }

    private func dismissChromeImmediately() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        isPointerInTopChrome = false
        isPointerInBottomChrome = false
        applyChromeVisibility(visible: false, animated: true)
    }

    private func applyChromeVisibility(visible: Bool, animated: Bool) {
        chromeVisible = visible
        let headerAlpha: CGFloat = visible ? 1 : 0
        let bottomAlpha: CGFloat = (visible || transferBarSticky) ? 1 : 0
        let buttons: [NSButton?] = [
            window?.standardWindowButton(.closeButton),
            window?.standardWindowButton(.miniaturizeButton),
            window?.standardWindowButton(.zoomButton)
        ]

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                headerBar.animator().alphaValue = headerAlpha
                dockedNavBar.animator().alphaValue = bottomAlpha
                for button in buttons {
                    button?.animator().alphaValue = headerAlpha
                }
            }
        } else {
            headerBar.alphaValue = headerAlpha
            dockedNavBar.alphaValue = bottomAlpha
            for button in buttons {
                button?.alphaValue = headerAlpha
            }
        }
    }

    // MARK: - Drag & Drop & Transfer Status

    private func setDropOverlayVisible(_ visible: Bool) {
        isDraggingFile = visible
        dropOverlay.isHidden = !visible
        if visible {
            dropOverlay.needsLayout = true
            dropOverlay.layoutSubtreeIfNeeded()
        }
    }

    private func handleDroppedFiles(_ urls: [URL], refusedFolder: Bool) {
        if refusedFolder && urls.isEmpty {
            showTransferStatus(
                text: "Folders aren’t supported — drop files only",
                progress: nil,
                isError: true,
                autoClear: true
            )
            return
        }
        if urls.isEmpty {
            showTransferStatus(
                text: "Couldn’t read dropped items",
                progress: nil,
                isError: true,
                autoClear: true
            )
            return
        }
        if refusedFolder {
            showTransferStatus(
                text: "Skipping folders — sending \(urls.count) file(s)…",
                progress: 0.05,
                isError: false,
                autoClear: false
            )
        } else {
            let label = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
            showTransferStatus(
                text: "Sending \(label)…",
                progress: 0.05,
                isError: false,
                autoClear: false
            )
        }
        onDropFiles?(urls)
    }

    /// Updates the compact transfer progress bar inside the bottom chrome strip.
    func showTransferStatus(
        text: String,
        progress: Double?,
        isError: Bool,
        autoClear: Bool
    ) {
        transferClearWorkItem?.cancel()
        transferClearWorkItem = nil

        transferBarActive = true
        transferBarSticky = true
        navStack.isHidden = true
        transferStack.isHidden = false
        transferLabel.stringValue = text
        transferLabel.textColor = isError ? NSColor.systemOrange : CastViewerChromeButton.cream

        if let progress {
            let clamped = max(0.02, min(1.0, progress))
            transferProgressTrack.isHidden = false
            transferProgressFill.layer?.backgroundColor = (
                isError ? NSColor.systemOrange : CastViewerChromeButton.copper
            ).cgColor
            updateProgressMultiplier(clamped)
        } else {
            transferProgressTrack.isHidden = true
        }
        applyChromeVisibility(visible: chromeVisible, animated: true)

        if autoClear {
            let item = DispatchWorkItem { [weak self] in
                self?.clearTransferStatus()
            }
            transferClearWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.transferLingerDuration, execute: item)
        }
    }

    func clearTransferStatus() {
        transferClearWorkItem?.cancel()
        transferClearWorkItem = nil
        transferBarActive = false
        transferBarSticky = false
        transferStack.isHidden = true
        navStack.isHidden = false
        applyChromeVisibility(visible: isPointerInTopChrome || isPointerInBottomChrome, animated: true)
    }

    private func updateProgressMultiplier(_ multiplier: Double) {
        guard let old = transferProgressWidthConstraint else { return }
        old.isActive = false
        let next = transferProgressFill.widthAnchor.constraint(
            equalTo: transferProgressTrack.widthAnchor,
            multiplier: CGFloat(multiplier)
        )
        next.isActive = true
        transferProgressWidthConstraint = next
        transferProgressTrack.layoutSubtreeIfNeeded()
    }

    // MARK: - Actions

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

    private var chromeWidthTotal: Double { Double(Self.sidePadding * 2) }
    private var chromeHeightTotal: Double {
        Double(Self.headerHeight + Self.dockedBarHeight + (Self.chromeGap * 2))
    }

    func applyLayout(streamWidth: Int, streamHeight: Int) {
        self.streamWidth = Double(max(1, streamWidth))
        self.streamHeight = Double(max(1, streamHeight))
        guard let window,
              let screen = window.screen ?? NSScreen.main
        else { return }
        let visible = screen.visibleFrame
        let availWidth = max(200, visible.size.width - chromeWidthTotal)
        let availHeight = max(200, visible.size.height - chromeHeightTotal)
        let layoutScreen = CastViewerLayout.Screen(
            visible: .init(
                x: visible.origin.x,
                y: visible.origin.y,
                width: availWidth,
                height: availHeight
            ),
            backingScale: screen.backingScaleFactor
        )
        let frame = CastViewerLayout.initialFrame(
            streamWidth: streamWidth,
            streamHeight: streamHeight,
            screen: layoutScreen
        )
        let totalWidth = frame.width + chromeWidthTotal
        let totalHeight = frame.height + chromeHeightTotal
        let originY = max(visible.origin.y, visible.origin.y + (visible.size.height - totalHeight) / 2)
        window.setFrame(
            NSRect(x: frame.x, y: originY, width: totalWidth, height: totalHeight),
            display: true,
            animate: true
        )
        displayLayer.contentsScale = screen.backingScaleFactor
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard streamWidth > 0, streamHeight > 0 else { return frameSize }
        let constrained = CastViewerLayout.constrainWindowSize(
            proposed: (width: Double(frameSize.width), height: Double(frameSize.height)),
            chrome: (width: chromeWidthTotal, height: chromeHeightTotal),
            streamWidth: Int(streamWidth),
            streamHeight: Int(streamHeight)
        )
        return NSSize(width: constrained.width, height: constrained.height)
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
        hideWorkItem?.cancel()
        transferClearWorkItem?.cancel()
        if let window {
            CastViewerRegistry.shared.unregister(window)
        }
        onClose?()
    }

    override func keyDown(with event: NSEvent) {
        handleKey(event)
    }

    private func handleMouseDown(at point: NSPoint) {
        if chromeVisible {
            dismissChromeImmediately()
        }
        guard controlState.mode.isInteractive else {
            if !transferBarActive {
                let message = controlState.mode == .needsPermission
                    ? "Enable Duetoo Accessibility on the device to control"
                    : "Remote control unavailable on this device"
                showTransferStatus(
                    text: message,
                    progress: nil,
                    isError: true,
                    autoClear: true
                )
            }
            return
        }
        guard let mapped = mapPoint(point, clamp: false) else { return }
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
        if chromeVisible {
            dismissChromeImmediately()
        }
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
        if chromeVisible {
            dismissChromeImmediately()
        }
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
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "w":
                window?.close()
                return
            case "m":
                window?.performMiniaturize(nil)
                return
            default:
                break
            }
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
