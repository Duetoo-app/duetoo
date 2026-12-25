import Foundation
import CoreGraphics
import ApplicationServices
import DuetooCore

/// Injects Spec 028 `PenEvent` samples into macOS as native CoreGraphics
/// tablet-point events with linear 16-bit pressure and X/Y tilt.
final class PenStylusInjector {
    private struct DevicePenState {
        var lastPosition: CGPoint = .zero
        var isTipDown = false
        var activeButton: CGMouseButton = .left
    }

    private let lock = NSLock()
    private var states: [Data: DevicePenState] = [:]
    private let source: CGEventSource? = {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    func inject(_ event: PenEvent, deviceId: Data, displayID: CGDirectDisplayID) {
        let bounds = CGDisplayBounds(displayID)
        guard bounds.width > 0, bounds.height > 0 else { return }
        let position = mapPoint(event: event, bounds: bounds)

        lock.lock()
        var state = states[deviceId] ?? DevicePenState()
        state.lastPosition = position
        let postSpec = transition(state: &state, event: event)
        states[deviceId] = state
        lock.unlock()

        if let (mouseType, button) = postSpec {
            postTabletMouse(type: mouseType, position: position, button: button, event: event)
        }
    }

    /// Releases any held stylus tip for `deviceId` so a View-only downgrade or
    /// disconnect cannot leave another device's stroke affected or stuck.
    func releaseIfActive(for deviceId: Data) {
        lock.lock()
        guard var state = states[deviceId], state.isTipDown else {
            lock.unlock()
            return
        }
        let position = state.lastPosition
        let button = state.activeButton
        state.isTipDown = false
        states[deviceId] = state
        lock.unlock()

        let mouseType: CGEventType = button == .right ? .rightMouseUp : .leftMouseUp
        if let cgEvent = CGEvent(
            mouseEventSource: source,
            mouseType: mouseType,
            mouseCursorPosition: position,
            mouseButton: button
        ) {
            cgEvent.setIntegerValueField(
                .mouseEventSubtype,
                value: Int64(CGEventMouseSubtype.tabletPoint.rawValue)
            )
            cgEvent.setDoubleValueField(.tabletEventPointPressure, value: 0.0)
            cgEvent.post(tap: .cghidEventTap)
        }
    }

    private func transition(
        state: inout DevicePenState,
        event: PenEvent
    ) -> (CGEventType, CGMouseButton)? {
        switch event.action {
        case .hoverEnter, .hoverMove:
            return (.mouseMoved, .left)
        case .hoverExit:
            return nil
        case .down:
            let button: CGMouseButton = (event.buttons & PenButtonMask.primaryBarrel) != 0 ? .right : .left
            state.activeButton = button
            state.isTipDown = true
            return (button == .right ? .rightMouseDown : .leftMouseDown, button)
        case .move:
            if state.isTipDown {
                let mouseType: CGEventType = state.activeButton == .right
                    ? .rightMouseDragged : .leftMouseDragged
                return (mouseType, state.activeButton)
            }
            return (.mouseMoved, .left)
        case .up, .cancel:
            guard state.isTipDown else { return nil }
            state.isTipDown = false
            let mouseType: CGEventType = state.activeButton == .right ? .rightMouseUp : .leftMouseUp
            return (mouseType, state.activeButton)
        }
    }

    private func mapPoint(event: PenEvent, bounds: CGRect) -> CGPoint {
        let x = bounds.minX + (CGFloat(event.normalizedX) * bounds.width)
        let y = bounds.minY + (CGFloat(event.normalizedY) * bounds.height)
        return CGPoint(
            x: min(max(x, bounds.minX), bounds.maxX),
            y: min(max(y, bounds.minY), bounds.maxY)
        )
    }

    private func postTabletMouse(
        type: CGEventType,
        position: CGPoint,
        button: CGMouseButton,
        event: PenEvent
    ) {
        guard let cgEvent = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: position,
            mouseButton: button
        ) else { return }
        cgEvent.setIntegerValueField(
            .mouseEventSubtype,
            value: Int64(CGEventMouseSubtype.tabletPoint.rawValue)
        )
        cgEvent.setDoubleValueField(.tabletEventPointPressure, value: event.normalizedPressure)
        cgEvent.setDoubleValueField(.tabletEventTiltX, value: event.normalizedTiltX)
        cgEvent.setDoubleValueField(.tabletEventTiltY, value: event.normalizedTiltY)
        var buttonMask: Int64 = event.action.isContact ? 1 : 0
        if (event.buttons & PenButtonMask.primaryBarrel) != 0 { buttonMask |= 2 }
        if (event.buttons & PenButtonMask.secondaryBarrel) != 0 { buttonMask |= 4 }
        cgEvent.setIntegerValueField(.tabletEventPointButtons, value: buttonMask)
        // Pointer type: 1 = pen, 3 = eraser (AppKit/CoreGraphics tablet proximity convention).
        let pointerType: Int64 = event.toolType == .eraser ? 3 : 1
        cgEvent.setIntegerValueField(.tabletProximityEventPointerType, value: pointerType)
        cgEvent.post(tap: .cghidEventTap)
    }
}
