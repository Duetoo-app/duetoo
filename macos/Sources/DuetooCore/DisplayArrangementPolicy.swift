import Foundation

/// Pure layout helpers for placing Duetoo virtual panels beside the built-in
/// display after breaking a hardware-mirror set (Spec 014).
public enum DisplayArrangementPolicy {
    public struct PanelSize: Equatable, Sendable {
        public var key: String
        public var logicalWidth: Int
        public var logicalHeight: Int

        public init(key: String, logicalWidth: Int, logicalHeight: Int) {
            self.key = key
            self.logicalWidth = logicalWidth
            self.logicalHeight = logicalHeight
        }
    }

    public struct Origin: Equatable, Sendable {
        public var key: String
        public var x: Int32
        public var y: Int32

        public init(key: String, x: Int32, y: Int32) {
            self.key = key
            self.x = x
            self.y = y
        }
    }

    /// Stable panel order: primary Mirror first, then Extend keys sorted.
    /// Dictionary iteration order must not drive layout.
    public static func orderedPanels(_ panels: [PanelSize]) -> [PanelSize] {
        panels.sorted { lhs, rhs in
            let lPrimary = lhs.key == "primary-mirror"
            let rPrimary = rhs.key == "primary-mirror"
            if lPrimary != rPrimary { return lPrimary && !rPrimary }
            return lhs.key < rhs.key
        }
    }

    /// Places panels left-to-right starting at `anchorMaxX` — the right edge
    /// of the physical desktop (built-in + HDMI/external), never assuming
    /// main == built-in.
    public static func origins(
        anchorMaxX: Int,
        panels: [PanelSize]
    ) -> [Origin] {
        var x = Int32(max(anchorMaxX, 0))
        var out: [Origin] = []
        for panel in orderedPanels(panels) {
            out.append(Origin(key: panel.key, x: x, y: 0))
            x += Int32(max(panel.logicalWidth, 1))
        }
        return out
    }

    /// Back-compat wrapper: single-display desks where anchor == built-in width.
    public static func origins(
        builtInWidthPoints: Int,
        panels: [PanelSize]
    ) -> [Origin] {
        origins(anchorMaxX: builtInWidthPoints, panels: panels)
    }

    /// True when every panel sits at or past the physical-desktop anchor.
    public static func originsAreToTheRight(
        anchorMaxX: Int,
        panelOriginXs: [Int]
    ) -> Bool {
        let minX = max(anchorMaxX, 0)
        return panelOriginXs.allSatisfy { $0 >= minX }
    }

    public static func originsAreToTheRight(
        builtInWidthPoints: Int,
        panelOriginXs: [Int]
    ) -> Bool {
        originsAreToTheRight(
            anchorMaxX: builtInWidthPoints,
            panelOriginXs: panelOriginXs
        )
    }

    public struct Rect: Equatable, Sendable {
        public var x: Int
        public var y: Int
        public var width: Int
        public var height: Int

        public init(x: Int, y: Int, width: Int, height: Int) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// Axis-aligned overlap test (inclusive edges count as overlap).
    public static func rectsOverlap(_ lhs: Rect, _ rhs: Rect) -> Bool {
        let lhsMaxX = lhs.x + lhs.width
        let lhsMaxY = lhs.y + lhs.height
        let rhsMaxX = rhs.x + rhs.width
        let rhsMaxY = rhs.y + rhs.height
        return lhs.x < rhsMaxX && lhsMaxX > rhs.x
            && lhs.y < rhsMaxY && lhsMaxY > rhs.y
    }

    /// Panel is well-placed when independent and not overlapping any physical
    /// (built-in/HDMI) rect. Prefer this over live physicalMaxX checks — macOS
    /// often shoves the laptop panel when a virtual display appears.
    public static func isWellPlacedAmongPhysical(
        panel: Rect,
        physical: [Rect]
    ) -> Bool {
        !physical.contains { rectsOverlap(panel, $0) }
    }

    /// Acceptable Duetoo placement: at/past the **session** physical anchor
    /// (captured before any virtuals) **and** not overlapping physical rects.
    ///
    /// A panel sitting in a gap between HDMI and the laptop (after the OS
    /// shoves the built-in) can pass overlap-only checks — still reject it.
    public static func isAcceptableVirtualPlacement(
        panel: Rect,
        sessionPhysicalAnchorMaxX: Int,
        physical: [Rect]
    ) -> Bool {
        originsAreToTheRight(
            anchorMaxX: sessionPhysicalAnchorMaxX,
            panelOriginXs: [panel.x]
        ) && isWellPlacedAmongPhysical(panel: panel, physical: physical)
    }

    /// Cocoa-space frame for a dirty-refresh window inside an `NSScreen.frame`.
    /// Never pass `CGDisplayBounds` here — CG y-down vs AppKit y-up puts the
    /// window on the wrong display and Extend SC starves.
    ///
    /// Defaults are a 2×2 corner pixel so Extend capture does not show a
    /// visible colored square (roadmap-night MatePad report).
    public static func refreshWindowFrame(
        screenFrame: Rect,
        inset: Int = 0,
        maxWidth: Int = VirtualDisplayRefreshPolicy.refreshPixelSize,
        maxHeight: Int = VirtualDisplayRefreshPolicy.refreshPixelSize
    ) -> Rect {
        let inset = max(inset, 0)
        let width = max(1, min(maxWidth, max(1, screenFrame.width - inset * 2)))
        let height = max(1, min(maxHeight, max(1, screenFrame.height - inset * 2)))
        return Rect(
            x: screenFrame.x + inset,
            y: screenFrame.y + inset,
            width: width,
            height: height
        )
    }

    /// Start X for placing Duetoo panels. On retry after a failed landing,
    /// jump past the failed origin so we do not park on HDMI again.
    public static func placementStartX(
        sessionAnchorMaxX: Int,
        livePhysicalMaxX: Int,
        attempt: Int,
        lastFailedOriginX: Int? = nil,
        failedPanelWidth: Int = 1228
    ) -> Int {
        var start = max(sessionAnchorMaxX, livePhysicalMaxX, 0)
        if attempt > 0, let failed = lastFailedOriginX {
            let pastFailed = failed + max(failedPanelWidth, 1) + 64
            start = max(start, pastFailed)
            // Extra slack on later attempts (macOS sometimes clamps).
            start += attempt * 256
        }
        return start
    }

    /// True when every saved physical pin is still present at its origin
    /// (matched by vendor/product/serial — never by list index).
    public static func physicalPinsPreserved(
        pins: [DisplayIdentityPolicy.PhysicalPin],
        live: [DisplayIdentityPolicy.Snapshot],
        originTolerance: Int = 2
    ) -> Bool {
        for pin in pins {
            guard let snap = DisplayIdentityPolicy.match(pin: pin, in: live)
            else { return false }
            if abs(snap.originX - pin.originX) > originTolerance { return false }
            if abs(snap.originY - pin.originY) > originTolerance { return false }
        }
        return true
    }

    /// Virtual panel is usable for capture / cursor only when active and not
    /// stuck in a hardware mirror set.
    public static func isIndependentPanel(
        isActive: Bool,
        isHardwareMirrored: Bool
    ) -> Bool {
        isActive && !isHardwareMirrored
    }

    public static let hardwareMirrorFailureReason =
        "virtual display stayed in a hardware mirror set " +
        "(cursor cannot enter; capture shows the built-in screen)"
}
