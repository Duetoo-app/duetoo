import Foundation

/// Maps Spec 018 touch event types to host injection actions (pure).
public enum GestureInjectAction: Equatable, Sendable {
    case leftDown
    case leftDrag
    case leftUp
    case mouseMoved
    case scroll(deltaY: Double)
    case rightDown
    case rightUp
    case pinch(scaleDelta: Double)
}

public enum GestureInjectPolicy {
    /// Pixel wheel scale for SCROLL packets (Spec 004 / 018 FR-010).
    public static let scrollPixelScale: Double = 50

    /// Ctrl+scroll magnitude per unit pinch pressure delta.
    public static let pinchScrollScale: Double = 80

    public static func action(
        for event: TouchEvent,
        isDragging: Bool
    ) -> GestureInjectAction {
        switch event.type {
        case .down:
            return .leftDown
        case .move:
            return isDragging ? .leftDrag : .mouseMoved
        case .up:
            return .leftUp
        case .scroll:
            return .scroll(deltaY: event.y)
        case .rightDown:
            return .rightDown
        case .rightUp:
            return .rightUp
        case .pinch:
            return .pinch(scaleDelta: event.pressure)
        }
    }

    public static func scrollWheelTicks(deltaY: Double) -> Int32 {
        ticks(from: (-deltaY) * scrollPixelScale)
    }

    public static func pinchWheelTicks(scaleDelta: Double) -> Int32 {
        ticks(from: (-scaleDelta) * pinchScrollScale)
    }

    /// Convert a scaled wheel delta without trapping on huge / non-finite values.
    private static func ticks(from scaled: Double) -> Int32 {
        guard scaled.isFinite else {
            return scaled < 0 ? Int32.min : Int32.max
        }
        if scaled >= Double(Int32.max) { return Int32.max }
        if scaled <= Double(Int32.min) { return Int32.min }
        return Int32(scaled)
    }
}
