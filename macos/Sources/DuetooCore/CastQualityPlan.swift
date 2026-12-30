import Foundation

/// Mac-chosen cast target on top of BitratePlan (Spec 024 Decision 2, I1).
public enum CastQualityPlan {
    public static let absolutePixelCap = 2_073_600
    public static let maxFps = 30
    public static let downlinkReduction = 0.60 // 40% reduction while downlink active

    public struct Target: Equatable, Sendable {
        public var maxPixels: Int
        public var fps: Int
        public var targetBps: Int
        public var codec: StreamCodec

        public init(maxPixels: Int, fps: Int, targetBps: Int, codec: StreamCodec) {
            self.maxPixels = maxPixels
            self.fps = fps
            self.targetBps = targetBps
            self.codec = codec
        }
    }

    // swiftlint:disable:next function_parameter_count
    public static func target(
        screenWidth: Int,
        screenHeight: Int,
        preset: QualityPreset,
        link: LinkKind,
        codec: StreamCodec,
        macToPhoneVideoActive: Bool,
        hostMaxPixels: Int = absolutePixelCap
    ) -> Target {
        let pixels = min(
            absolutePixelCap,
            hostMaxPixels,
            max(1, screenWidth) * max(1, screenHeight)
        )
        let fps = min(maxFps, preset.fps)
        // Approximate encode size used for bitrate: scale to pixel cap.
        let (scaledW, scaledH) = scaledSize(
            width: screenWidth,
            height: screenHeight,
            maxPixels: pixels
        )
        var bps = BitratePlan.targetBps(
            pixelWidth: scaledW,
            pixelHeight: scaledH,
            fps: fps,
            preset: preset,
            link: link,
            codec: codec
        )
        if macToPhoneVideoActive {
            bps = Int((Double(bps) * downlinkReduction).rounded())
            bps = max(link.absoluteFloorBps / 2, bps)
        }
        return Target(maxPixels: pixels, fps: fps, targetBps: bps, codec: codec)
    }

    /// Phone rescales Mac targetBps by final/encode pixel ratio.
    public static func rescaleBps(
        targetBps: Int,
        acceptedPixels: Int,
        finalPixels: Int
    ) -> Int {
        guard acceptedPixels > 0, finalPixels > 0 else { return targetBps }
        let scaled = Double(targetBps) * Double(finalPixels) / Double(acceptedPixels)
        return max(1, Int(scaled.rounded()))
    }

    public static func chooseCodec(
        phoneMask: UInt8,
        hostMask: UInt8,
        preferHevc: Bool = false
    ) -> ReverseCastCodec {
        let bothHevc = phoneMask & hostMask & ReverseCastCapability.codecHevc != 0
        let bothAvc = phoneMask & hostMask & ReverseCastCapability.codecAvc != 0
        if preferHevc, bothHevc { return .hevc }
        if bothAvc { return .avc }
        if bothHevc { return .hevc }
        return .avc
    }

    private static func scaledSize(
        width: Int,
        height: Int,
        maxPixels: Int
    ) -> (Int, Int) {
        let clampedW = max(1, width)
        let clampedH = max(1, height)
        let pixels = clampedW * clampedH
        if pixels <= maxPixels { return (clampedW, clampedH) }
        let scale = (Double(maxPixels) / Double(pixels)).squareRoot()
        return (max(1, Int(Double(clampedW) * scale)), max(1, Int(Double(clampedH) * scale)))
    }
}
