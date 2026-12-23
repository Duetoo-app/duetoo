import Foundation

/// Pure window sizing / aspect math (Spec 024 §3.7.4).
public enum CastViewerLayout {
    public static let fitFraction = 0.85
    public static let minimumShortEdge: Double = 160

    public struct Rect: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var centerX: Double { x + width / 2 }
        public var centerY: Double { y + height / 2 }
    }

    public struct Screen: Equatable, Sendable {
        public var visible: Rect
        public var backingScale: Double

        public init(visible: Rect, backingScale: Double) {
            self.visible = visible
            self.backingScale = max(1, backingScale)
        }
    }

    /// Initial window size in points: fit stream into 85% of visible frame,
    /// never larger than 1 video pixel per backing pixel.
    public static func initialFrame(
        streamWidth: Int,
        streamHeight: Int,
        screen: Screen
    ) -> Rect {
        let maxW = screen.visible.width * fitFraction
        let maxH = screen.visible.height * fitFraction
        let pixelCapW = Double(streamWidth) / screen.backingScale
        let pixelCapH = Double(streamHeight) / screen.backingScale
        var width = min(maxW, pixelCapW)
        var height = min(maxH, pixelCapH)
        let aspect = Double(max(1, streamWidth)) / Double(max(1, streamHeight))
        if width / height > aspect {
            width = height * aspect
        } else {
            height = width / aspect
        }
        (width, height) = clampMinimum(width: width, height: height)
        let x = screen.visible.centerX - width / 2
        let y = screen.visible.centerY - height / 2
        return clampToVisible(
            Rect(x: x, y: y, width: width, height: height),
            screen: screen.visible
        )
    }

    /// Keep long edge, change the other for new aspect, keep center.
    public static func resizeKeepingLongEdge(
        current: Rect,
        streamWidth: Int,
        streamHeight: Int,
        visible: Rect
    ) -> Rect {
        let aspect = Double(max(1, streamWidth)) / Double(max(1, streamHeight))
        let longIsWidth = current.width >= current.height
        var width: Double
        var height: Double
        if longIsWidth {
            width = current.width
            height = width / aspect
        } else {
            height = current.height
            width = height * aspect
        }
        (width, height) = clampMinimum(width: width, height: height)
        let rect = Rect(
            x: current.centerX - width / 2,
            y: current.centerY - height / 2,
            width: width,
            height: height
        )
        return clampToVisible(rect, screen: visible)
    }

    public static func actualPixelsSize(
        streamWidth: Int,
        streamHeight: Int,
        backingScale: Double
    ) -> (width: Double, height: Double) {
        let scale = max(1, backingScale)
        return (Double(streamWidth) / scale, Double(streamHeight) / scale)
    }

    /// Constrains a proposed outer window size so the inner video viewport keeps
    /// the exact stream aspect ratio while fixed chrome and shadow margins stay constant.
    public static func constrainWindowSize(
        proposed: (width: Double, height: Double),
        chrome: (width: Double, height: Double),
        streamWidth: Int,
        streamHeight: Int
    ) -> (width: Double, height: Double) {
        guard streamWidth > 0, streamHeight > 0 else {
            return proposed
        }
        let aspect = Double(streamWidth) / Double(streamHeight)
        var videoW = max(1, proposed.width - chrome.width)
        var videoH = max(1, proposed.height - chrome.height)
        // Pick the dimension closer to the user's drag ratio while staying inside the proposal.
        if videoW / videoH > aspect {
            videoW = videoH * aspect
        } else {
            videoH = videoW / aspect
        }
        (videoW, videoH) = clampMinimum(width: videoW, height: videoH)
        return (videoW + chrome.width, videoH + chrome.height)
    }

    private static func clampMinimum(
        width: Double,
        height: Double
    ) -> (Double, Double) {
        let short = min(width, height)
        if short >= minimumShortEdge { return (width, height) }
        let factor = minimumShortEdge / max(short, 1)
        return (width * factor, height * factor)
    }

    private static func clampToVisible(_ rect: Rect, screen: Rect) -> Rect {
        var x = rect.x
        var y = rect.y
        let clampedWidth = min(rect.width, screen.width)
        let clampedHeight = min(rect.height, screen.height)
        if x < screen.x { x = screen.x }
        if y < screen.y { y = screen.y }
        if x + clampedWidth > screen.x + screen.width {
            x = screen.x + screen.width - clampedWidth
        }
        if y + clampedHeight > screen.y + screen.height {
            y = screen.y + screen.height - clampedHeight
        }
        return Rect(x: x, y: y, width: clampedWidth, height: clampedHeight)
    }
}
