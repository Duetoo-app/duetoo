import AppKit

/// Minimalist AppKit button with subtle hover and warm copper (`#E7A15A`) active/hover tint
/// for the Reverse Cast window header and docked bottom navigation bar.
final class CastViewerChromeButton: NSButton {
    static let copper = NSColor(srgbRed: 0xE7 / 255.0, green: 0xA1 / 255.0, blue: 0x5A / 255.0, alpha: 1)
    static let cream = NSColor(srgbRed: 0xF4 / 255.0, green: 0xF1 / 255.0, blue: 0xEA / 255.0, alpha: 0.88)
    static let muted = NSColor(srgbRed: 0xA8 / 255.0, green: 0xA5 / 255.0, blue: 0x9C / 255.0, alpha: 1)

    var isCopperActive = false {
        didSet { updateAppearance() }
    }

    private var isHovered = false {
        didSet { updateAppearance() }
    }

    convenience init(
        symbolName: String,
        accessibilityLabel: String,
        target: AnyObject?,
        action: Selector,
        pointSize: CGFloat = 13
    ) {
        self.init(frame: .zero)
        self.target = target
        self.action = action
        self.isBordered = false
        self.bezelStyle = .inline
        self.wantsLayer = true
        self.layer?.cornerRadius = 6
        self.setAccessibilityLabel(accessibilityLabel)
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        self.image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: accessibilityLabel
        )?.withSymbolConfiguration(config)
        self.imagePosition = .imageOnly
        self.toolTip = accessibilityLabel
        updateAppearance()
    }

    func setSymbol(_ symbolName: String, pointSize: CGFloat = 12.5) {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        self.image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: accessibilityLabel()
        )?.withSymbolConfiguration(config)
        updateAppearance()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func mouseDown(with event: NSEvent) {
        if isEnabled {
            layer?.backgroundColor = Self.copper.withAlphaComponent(0.24).cgColor
        }
        super.mouseDown(with: event)
        updateAppearance()
    }

    private func updateAppearance() {
        guard isEnabled else {
            contentTintColor = Self.muted.withAlphaComponent(0.35)
            layer?.backgroundColor = NSColor.clear.cgColor
            return
        }
        if isCopperActive {
            contentTintColor = Self.copper
            layer?.backgroundColor = Self.copper.withAlphaComponent(isHovered ? 0.24 : 0.14).cgColor
        } else if isHovered {
            contentTintColor = Self.copper
            layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        } else {
            contentTintColor = Self.cream
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }
}

/// Transparent hover-detection strip for the reserved top/bottom chrome zones.
/// Uses a `0.001`-alpha backing surface strictly on this strip so macOS delivers
/// mouseEntered/Exited events even while visible chrome is faded out to `alphaValue = 0`.
final class ChromeHoverStripView: NSView {
    var onHoverChanged: ((Bool) -> Void)?
    private let allowsWindowDrag: Bool

    init(allowsWindowDrag: Bool) {
        self.allowsWindowDrag = allowsWindowDrag
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.001).cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var mouseDownCanMoveWindow: Bool { allowsWindowDrag }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(
            NSTrackingArea(
                rect: bounds,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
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
        if allowsWindowDrag {
            window?.performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
}

/// Dashed copper drop overlay rendered inside the rounded video viewport while
/// files are dragged over the Reverse Cast screen.
final class CastDropOverlayView: NSView {
    private let dashedBorder = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor(
            srgbRed: 16.0 / 255.0,
            green: 17.0 / 255.0,
            blue: 20.0 / 255.0,
            alpha: 0.82
        ).cgColor
        layer?.cornerRadius = 18
        layer?.masksToBounds = true

        dashedBorder.strokeColor = CastViewerChromeButton.copper.cgColor
        dashedBorder.fillColor = NSColor.clear.cgColor
        dashedBorder.lineWidth = 2
        dashedBorder.lineDashPattern = [7, 5]
        layer?.addSublayer(dashedBorder)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        let icon = NSImageView()
        let config = NSImage.SymbolConfiguration(pointSize: 28, weight: .medium)
        icon.image = NSImage(
            systemSymbolName: "arrow.down.doc",
            accessibilityDescription: "Drop files"
        )?.withSymbolConfiguration(config)
        icon.contentTintColor = CastViewerChromeButton.copper

        let title = NSTextField(labelWithString: "Drop to save to Downloads/Duetoo")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = CastViewerChromeButton.cream
        title.alignment = .center
        title.lineBreakMode = .byWordWrapping
        title.maximumNumberOfLines = 2

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(title)
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -18)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let inset = bounds.insetBy(dx: 10, dy: 10)
        dashedBorder.frame = bounds
        dashedBorder.path = CGPath(
            roundedRect: inset,
            cornerWidth: 12,
            cornerHeight: 12,
            transform: nil
        )
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class InteractiveLayerHostView: NSView {
    var onMouseDown: ((NSPoint) -> Void)?
    var onMouseDragged: ((NSPoint) -> Void)?
    var onMouseUp: ((NSPoint) -> Void)?
    var onScroll: ((NSPoint, CGFloat, CGFloat) -> Void)?
    var onKeyDown: ((NSEvent) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onDragHoverChanged: ((Bool) -> Void)?
    var onDropFileURLs: (([URL], Bool) -> Void)?

    init(layer: CALayer) {
        super.init(frame: .zero)
        // Layer-hosting NSView requires assigning layer BEFORE setting wantsLayer = true.
        self.layer = layer
        self.wantsLayer = true
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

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

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard hasFileURLs(in: sender) else { return [] }
        onDragHoverChanged?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard hasFileURLs(in: sender) else { return [] }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragHoverChanged?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDragHoverChanged?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragHoverChanged?(false)
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let objects = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: options
        ) as? [URL], !objects.isEmpty else {
            onDropFileURLs?([], false)
            return false
        }
        var files: [URL] = []
        var refusedFolder = false
        for url in objects {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
                continue
            }
            if isDir.boolValue {
                refusedFolder = true
            } else {
                files.append(url)
            }
        }
        onDropFileURLs?(files, refusedFolder)
        return !files.isEmpty || refusedFolder
    }

    private func hasFileURLs(in info: NSDraggingInfo) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: options)
    }
}
