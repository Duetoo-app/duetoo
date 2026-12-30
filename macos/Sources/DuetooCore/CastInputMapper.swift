import Foundation

/// Pure coordinate mapper from Mac AppKit view space (bottom-left origin)
/// to Android normalized screen space (`0..65535`, top-left origin) for Spec 025.
public enum CastInputMapper {
    public struct Point: Equatable, Sendable {
        public let normX: UInt16
        public let normY: UInt16

        public init(normX: UInt16, normY: UInt16) {
            self.normX = normX
            self.normY = normY
        }
    }

    // swiftlint:disable:next function_parameter_count
    public static func map(
        viewX: Double,
        viewY: Double,
        viewWidth: Double,
        viewHeight: Double,
        streamWidth: Double,
        streamHeight: Double,
        clampToBounds: Bool
    ) -> Point? {
        guard viewWidth > 0, viewHeight > 0, streamWidth > 0, streamHeight > 0 else {
            return nil
        }
        let viewAspect = viewWidth / viewHeight
        let streamAspect = streamWidth / streamHeight
        let fittedW: Double
        let fittedH: Double
        if viewAspect > streamAspect {
            fittedH = viewHeight
            fittedW = fittedH * streamAspect
        } else {
            fittedW = viewWidth
            fittedH = fittedW / streamAspect
        }
        let originX = (viewWidth - fittedW) * 0.5
        let originY = (viewHeight - fittedH) * 0.5

        var relX = (viewX - originX) / fittedW
        // AppKit origin is bottom-left; Android origin is top-left.
        var relY = 1.0 - ((viewY - originY) / fittedH)

        if !clampToBounds {
            if relX < 0 || relX > 1 || relY < 0 || relY > 1 {
                return nil
            }
        }
        relX = min(max(relX, 0.0), 1.0)
        relY = min(max(relY, 0.0), 1.0)
        return Point(
            normX: UInt16((relX * 65535.0).rounded()),
            normY: UInt16((relY * 65535.0).rounded())
        )
    }
}
