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

final class InteractiveLayerHostView: NSView {
    var onMouseDown: ((NSPoint) -> Void)?
    var onMouseDragged: ((NSPoint) -> Void)?
    var onMouseUp: ((NSPoint) -> Void)?
    var onScroll: ((NSPoint, CGFloat, CGFloat) -> Void)?
    var onKeyDown: ((NSEvent) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    init(layer: CALayer) {
        super.init(frame: .zero)
        // Layer-hosting NSView requires assigning layer BEFORE setting wantsLayer = true.
        self.layer = layer
        self.wantsLayer = true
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
}
