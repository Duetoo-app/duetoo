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

    /// Places panels left-to-right starting at the built-in display's maxX.
    /// Prefer positive X (right of built-in) so the cursor can enter and
    /// ScreenCaptureKit keeps producing dirty frames.
    public static func origins(
        builtInWidthPoints: Int,
        panels: [PanelSize]
    ) -> [Origin] {
        var x = Int32(max(builtInWidthPoints, 0))
        var out: [Origin] = []
        for panel in orderedPanels(panels) {
            out.append(Origin(key: panel.key, x: x, y: 0))
            x += Int32(max(panel.logicalWidth, 1))
        }
        return out
    }

    /// True when every panel sits at or to the right of the built-in maxX.
    public static func originsAreToTheRight(
        builtInWidthPoints: Int,
        panelOriginXs: [Int]
    ) -> Bool {
        let minX = max(builtInWidthPoints, 0)
        return panelOriginXs.allSatisfy { $0 >= minX }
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
