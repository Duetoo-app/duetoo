import Foundation

public struct DisplayPlan: Equatable, Sendable {
    public var logicalWidth: Int
    public var logicalHeight: Int
    public var scale: Int

    public var pixelWidth: Int { logicalWidth * scale }
    public var pixelHeight: Int { logicalHeight * scale }

    public static let fallback = DisplayPlan(logicalWidth: 1280, logicalHeight: 800, scale: 2)

    public init(logicalWidth: Int, logicalHeight: Int, scale: Int) {
        self.logicalWidth = logicalWidth
        self.logicalHeight = logicalHeight
        self.scale = scale
    }

    /// Matches the tablet's pixel aspect with Balanced-era defaults
    /// (cap 2560, HiDPI when long edge ≥ 2000). Prefer
    /// `matching(widthPx:heightPx:preset:densityDpi:)` for Spec 016 presets.
    public static func matching(widthPx: Int, heightPx: Int) -> DisplayPlan {
        matching(
            widthPx: widthPx,
            heightPx: heightPx,
            preset: .balanced,
            densityDpi: 0
        )
    }

    /// Spec 016 Decision 2 — preset caps + native Sharp match + HiDPI policy.
    public static func matching(
        widthPx: Int,
        heightPx: Int,
        preset: QualityPreset,
        densityDpi: Int = 0
    ) -> DisplayPlan {
        guard widthPx >= 320, heightPx >= 240 else { return .fallback }
        var width = max(widthPx, heightPx)
        var height = min(widthPx, heightPx)
        let cap = preset.longEdgeCap
        if width > cap {
            height = max(2, (height * cap / width) / 2 * 2)
            width = cap
        }
        width = width / 2 * 2
        height = max(2, height / 2 * 2)
        let scale = hidpiScale(
            longEdge: width,
            densityDpi: densityDpi
        )
        if scale == 2 {
            return DisplayPlan(
                logicalWidth: max(1, width / 2),
                logicalHeight: max(1, height / 2),
                scale: 2
            )
        }
        return DisplayPlan(logicalWidth: width, logicalHeight: height, scale: 1)
    }

    /// HiDPI when long edge ≥ 2000 or densityDpi suggests ≥ 280 (Decision 2).
    public static func hidpiScale(longEdge: Int, densityDpi: Int) -> Int {
        if longEdge >= 2000 { return 2 }
        if densityDpi >= 280 { return 2 }
        return 1
    }
}
