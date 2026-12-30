import Foundation
import CoreGraphics
import ApplicationServices
import DuetooCore

class TouchInjector {
    private var lastPosition: CGPoint = .zero
    private var isDragging = false
    private var isRightDragging = false
    private let source: CGEventSource? = {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    func injectTouch(_ event: TouchEvent, displayID: CGDirectDisplayID) {
        guard let bounds = CGDisplayBounds(displayID) as CGRect? else {
            print("Failed to get display bounds for displayID: \(displayID)")
            return
        }

        let position = Self.mapPoint(event: event, bounds: bounds)
        apply(GestureInjectPolicy.action(for: event, isDragging: isDragging), at: position)
        if event.type != .scroll {
            lastPosition = position
        }
    }

    /// Releases held mouse buttons so a View-only downgrade cannot leave a drag stuck.
    func releaseIfDragging() {
        if isDragging {
            postMouse(type: .leftMouseUp, position: lastPosition, button: .left)
            isDragging = false
        }
        if isRightDragging {
            postMouse(type: .rightMouseUp, position: lastPosition, button: .right)
            isRightDragging = false
        }
    }

    private func apply(_ action: GestureInjectAction, at position: CGPoint) {
        switch action {
        case .leftDown:
            postMouse(type: .leftMouseDown, position: position, button: .left)
            isDragging = true
        case .leftDrag:
            postMouse(type: .leftMouseDragged, position: position, button: .left)
        case .mouseMoved:
            postMouse(type: .mouseMoved, position: position, button: .left)
        case .leftUp:
            postMouse(type: .leftMouseUp, position: position, button: .left)
            isDragging = false
        case .scroll(let deltaY):
            postScroll(ticks: GestureInjectPolicy.scrollWheelTicks(deltaY: deltaY))
        case .rightDown:
            releaseLeftIfNeeded()
            postMouse(type: .rightMouseDown, position: position, button: .right)
            isRightDragging = true
        case .rightUp:
            postMouse(type: .rightMouseUp, position: position, button: .right)
            isRightDragging = false
        case .pinch(let scaleDelta):
            releaseLeftIfNeeded()
            postCtrlScroll(
                ticks: GestureInjectPolicy.pinchWheelTicks(scaleDelta: scaleDelta)
            )
        }
    }

    private func releaseLeftIfNeeded() {
        guard isDragging else { return }
        postMouse(type: .leftMouseUp, position: lastPosition, button: .left)
        isDragging = false
    }

    private static func mapPoint(event: TouchEvent, bounds: CGRect) -> CGPoint {
        let x = bounds.minX + (CGFloat(event.x) * bounds.width)
        let y = bounds.minY + (CGFloat(event.y) * bounds.height)
        return CGPoint(
            x: min(max(x, bounds.minX), bounds.maxX),
            y: min(max(y, bounds.minY), bounds.maxY)
        )
    }

    private func postMouse(
        type: CGEventType,
        position: CGPoint,
        button: CGMouseButton
    ) {
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: position,
            mouseButton: button
        ) else { return }
        event.post(tap: .cghidEventTap)
    }

    private func postScroll(ticks: Int32) {
        let scrollEvent = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 1,
            wheel1: ticks,
            wheel2: 0,
            wheel3: 0
        )
        scrollEvent?.post(tap: .cghidEventTap)
    }

    private func postCtrlScroll(ticks: Int32) {
        guard let scrollEvent = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 1,
            wheel1: ticks,
            wheel2: 0,
            wheel3: 0
        ) else { return }
        scrollEvent.flags = .maskControl
        scrollEvent.post(tap: .cghidEventTap)
    }
}
