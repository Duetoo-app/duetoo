import Foundation
import CoreGraphics
import ApplicationServices
import DuetooCore

/// Injects Spec 028 `PenEvent` samples into macOS as native CoreGraphics
/// tablet-point events with linear 16-bit pressure and X/Y tilt.
final class PenStylusInjector {
    private var lastPosition: CGPoint = .zero
    private var isTipDown = false
    private var activeButton: CGMouseButton = .left
    private let source: CGEventSource? = {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    func inject(_ event: PenEvent, displayID: CGDirectDisplayID) {
        let bounds = CGDisplayBounds(displayID)
        guard bounds.width > 0, bounds.height > 0 else { return }
        let position = mapPoint(event: event, bounds: bounds)
        lastPosition = position

        switch event.action {
        case .hoverEnter, .hoverMove:
            postTabletMouse(type: .mouseMoved, position: position, button: .left, event: event)
        case .hoverExit:
            break
        case .down:
            let button: CGMouseButton = (event.buttons & PenButtonMask.primaryBarrel) != 0 ? .right : .left
            activeButton = button
            isTipDown = true
            let mouseType: CGEventType = button == .right ? .rightMouseDown : .leftMouseDown
            postTabletMouse(type: mouseType, position: position, button: button, event: event)
        case .move:
            if isTipDown {
                let mouseType: CGEventType = activeButton == .right ? .rightMouseDragged : .leftMouseDragged
                postTabletMouse(type: mouseType, position: position, button: activeButton, event: event)
            } else {
                postTabletMouse(type: .mouseMoved, position: position, button: .left, event: event)
            }
        case .up, .cancel:
            if isTipDown {
                let mouseType: CGEventType = activeButton == .right ? .rightMouseUp : .leftMouseUp
                postTabletMouse(type: mouseType, position: position, button: activeButton, event: event)
                isTipDown = false
            }
        }
    }

    /// Releases any held stylus tip so a View-only downgrade or disconnect cannot leave a stroke stuck.
    func releaseIfActive() {
        guard isTipDown else { return }
        let mouseType: CGEventType = activeButton == .right ? .rightMouseUp : .leftMouseUp
        if let cgEvent = CGEvent(
            mouseEventSource: source,
            mouseType: mouseType,
            mouseCursorPosition: lastPosition,
            mouseButton: activeButton
        ) {
            cgEvent.setIntegerValueField(
                .mouseEventSubtype,
                value: Int64(CGEventMouseSubtype.tabletPoint.rawValue)
            )
            cgEvent.setDoubleValueField(.tabletEventPointPressure, value: 0.0)
            cgEvent.post(tap: .cghidEventTap)
        }
        isTipDown = false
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
