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

    /// Matches the tablet's pixel aspect. Panels around 2000px on the long
    /// edge become a HiDPI mode so points stay a comfortable desktop size.
    /// Anything larger is capped at 2560 pixels on the long edge.
    public static func matching(widthPx: Int, heightPx: Int) -> DisplayPlan {
        guard widthPx >= 320, heightPx >= 240 else { return .fallback }
        var width = max(widthPx, heightPx)
        var height = min(widthPx, heightPx)
        if width > 2560 {
            height = max(2, (height * 2560 / width) / 2 * 2)
            width = 2560
        }
        width = width / 2 * 2
        height = max(2, height / 2 * 2)
        if width >= 2000 {
            return DisplayPlan(logicalWidth: width / 2, logicalHeight: height / 2, scale: 2)
        }
        return DisplayPlan(logicalWidth: width, logicalHeight: height, scale: 1)
    }
}
