import AppKit
import CoreGraphics
import DuetooCore
import Foundation

/// macOS host coordinator for Spec 026 Shared Keyboard & Mouse (`0x0032 SHARED_KM`).
///
/// Uses `SharedKmEdgeController` for deterministic edge-crossing + `CGEventTap` to capture
/// host mouse/keyboard while focused on an Android device. Guarantees the Mac cursor can
/// never remain trapped via panic hotkey (`⌃⌥Esc`), session disconnect, and `deinit`.
final class SharedKmCoordinator {
    private let lock = NSLock()
    private let controller = SharedKmEdgeController()
    private var deviceStates: [Data: SharedKmState] = [:]
    private var extendedActiveDevices: Set<Data> = []
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var cursorHidden = false
    private var lastMoveSentMs: UInt64 = 0
    private var lockPoint = CGPoint.zero

    var onSendEnter: ((Data, SharedKmEnter) -> Void)?
    var onSendLeave: ((Data, SharedKmLeave) -> Void)?
    var onSendPointer: ((Data, SharedKmPointerEvent) -> Void)?
    var onSendKey: ((Data, CastKeyEvent) -> Void)?
    var onSendNav: ((Data, CastNavAction) -> Void)?

    deinit {
        stopTap()
        restoreHostCursorIfNeeded()
    }

    func updateRemoteState(_ state: SharedKmState, for deviceId: Data) {
        lock.lock()
        deviceStates[deviceId] = state
        let anyReady = deviceStates.values.contains { $0.mode.isReady }
        let needReturn = !state.mode.isReady && controller.activeDeviceId() == deviceId
        lock.unlock()

        if needReturn {
            forceReturnToHost(reason: .disconnect, notifyPeer: false)
        }
        DispatchQueue.main.async { [weak self] in
            if anyReady {
                self?.startTapIfNeeded()
            } else {
                self?.stopTap()
            }
        }
    }

    func setExtendedDisplayActive(_ active: Bool, for deviceId: Data) {
        lock.lock()
        if active {
            extendedActiveDevices.insert(deviceId)
        } else {
            extendedActiveDevices.remove(deviceId)
        }
        let needReturn = active && controller.activeDeviceId() == deviceId
        lock.unlock()
        if needReturn {
            forceReturnToHost(reason: .disconnect, notifyPeer: true)
        }
    }

    func handleRemoteLeave(for deviceId: Data) {
        lock.lock()
        let active = controller.activeDeviceId() == deviceId
        lock.unlock()
        if active {
            forceReturnToHost(reason: .screenLocked, notifyPeer: false)
        }
    }

    func forceReturnToHost(reason: SharedKmLeaveReason, notifyPeer: Bool) {
        let screen = mainScreenBounds()
        lock.lock()
        let effects = controller.forceReturn(reason: reason, screen: screen, notifyPeer: notifyPeer)
        lock.unlock()
        applyEffects(effects)
    }

    private func startTapIfNeeded() {
        guard eventTap == nil else { return }
        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let coord = Unmanaged<SharedKmCoordinator>.fromOpaque(userInfo).takeUnretainedValue()
                return coord.handleEvent(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            DuetooLog.log("SharedKmCoordinator: CGEventTap unavailable (grant Accessibility permission)")
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
    }

    private func stopTap() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
        restoreHostCursorIfNeeded()
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if type == .keyDown && isPanicHotkey(event) {
            lock.lock()
            let shouldConsume = controller.activeDeviceId() != nil || cursorHidden
            lock.unlock()
            if shouldConsume {
                forceReturnToHost(reason: .hotkey, notifyPeer: true)
                return nil
            }
        }
        switch type {
        case .mouseMoved, .leftMouseDragged:
            return handleMouseMove(event: event)
        case .leftMouseDown, .leftMouseUp, .rightMouseDown:
            return handleMouseButton(type: type, event: event)
        case .scrollWheel:
            return handleScroll(event: event)
        case .keyDown:
            return handleKeyDown(event: event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func handleMouseMove(event: CGEvent) -> Unmanaged<CGEvent>? {
        let loc = event.location
        let dx = event.getDoubleValueField(.mouseEventDeltaX)
        let dy = event.getDoubleValueField(.mouseEventDeltaY)
        let nowMs = DispatchTime.now().uptimeNanoseconds / 1_000_000
        let screen = mainScreenBounds()

        lock.lock()
        let targets = buildTargetsLocked()
        let effects = controller.onHostMouseMoved(
            x: Double(loc.x), y: Double(loc.y),
            deltaX: dx, deltaY: dy,
            nowMs: nowMs, screen: screen, targets: targets
        )
        let onDevice = controller.activeDeviceId() != nil
        let shouldSendMove = (nowMs &- lastMoveSentMs) >= 16
        if shouldSendMove && !effects.isEmpty {
            lastMoveSentMs = nowMs
        }
        lock.unlock()

        for effect in effects {
            if case .sendPointer = effect, !shouldSendMove { continue }
            applyEffect(effect)
        }
        if onDevice {
            CGWarpMouseCursorPosition(lockPoint)
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func handleMouseButton(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        lock.lock()
        guard let deviceId = controller.activeDeviceId(),
              let pos = controller.currentCursorNorm() else {
            lock.unlock()
            return Unmanaged.passUnretained(event)
        }
        lock.unlock()
        let action: SharedKmPointerAction
        switch type {
        case .leftMouseDown: action = .down
        case .leftMouseUp: action = .up
        case .rightMouseDown: action = .rightClick
        default: return Unmanaged.passUnretained(event)
        }
        let nowMs = UInt32(truncatingIfNeeded: DispatchTime.now().uptimeNanoseconds / 1_000_000)
        onSendPointer?(
            deviceId,
            SharedKmPointerEvent(
                action: action, normX: pos.x, normY: pos.y,
                deltaX: 0, deltaY: 0, timestampMs: nowMs
            )
        )
        return nil
    }

    private func handleScroll(event: CGEvent) -> Unmanaged<CGEvent>? {
        lock.lock()
        guard let deviceId = controller.activeDeviceId(),
              let pos = controller.currentCursorNorm() else {
            lock.unlock()
            return Unmanaged.passUnretained(event)
        }
        lock.unlock()
        let dx = Int16(max(-1000, min(1000, event.getIntegerValueField(.scrollWheelEventDeltaAxis2))))
        let dy = Int16(max(-1000, min(1000, event.getIntegerValueField(.scrollWheelEventDeltaAxis1))))
        if dx == 0 && dy == 0 { return nil }
        let nowMs = UInt32(truncatingIfNeeded: DispatchTime.now().uptimeNanoseconds / 1_000_000)
        onSendPointer?(
            deviceId,
            SharedKmPointerEvent(
                action: .scroll, normX: pos.x, normY: pos.y,
                deltaX: dx, deltaY: dy, timestampMs: nowMs
            )
        )
        return nil
    }

    private func handleKeyDown(event: CGEvent) -> Unmanaged<CGEvent>? {
        lock.lock()
        guard let deviceId = controller.activeDeviceId() else {
            lock.unlock()
            return Unmanaged.passUnretained(event)
        }
        lock.unlock()
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        if keyCode == 53 {
            onSendNav?(deviceId, CastNavAction(action: .back))
            return nil
        }
        if let nsEvent = NSEvent(cgEvent: event),
           let chars = nsEvent.characters, !chars.isEmpty,
           !nsEvent.modifierFlags.contains(.command),
           !nsEvent.modifierFlags.contains(.control) {
            onSendKey?(
                deviceId,
                CastKeyEvent(action: .text, logicalKey: .none, modifiers: 0, text: chars)
            )
        }
        return nil
    }

    private func applyEffects(_ effects: [SharedKmEdgeEffect]) {
        for effect in effects {
            applyEffect(effect)
        }
    }

    private func applyEffect(_ effect: SharedKmEdgeEffect) {
        switch effect {
        case let .captureHostInput(lockX, lockY):
            lockPoint = CGPoint(x: lockX, y: lockY)
            CGAssociateMouseAndMouseCursorPosition(0)
            if !cursorHidden {
                CGDisplayHideCursor(kCGNullDirectDisplay)
                cursorHidden = true
            }
        case let .releaseHostInput(restoreX, restoreY):
            let restore = CGPoint(x: restoreX, y: restoreY)
            restoreHostCursorIfNeeded(at: restore)
        case let .sendEnter(deviceId, enter):
            DuetooLog.log("SharedKm enter edge=\(enter.edge) entryNorm=\(enter.entryNorm)")
            onSendEnter?(deviceId, enter)
        case let .sendLeave(deviceId, leave):
            DuetooLog.log("SharedKm leave edge=\(leave.edge) reason=\(leave.reason)")
            onSendLeave?(deviceId, leave)
        case let .sendPointer(deviceId, event):
            onSendPointer?(deviceId, event)
        }
    }

    private func restoreHostCursorIfNeeded(at restorePoint: CGPoint? = nil) {
        CGAssociateMouseAndMouseCursorPosition(1)
        if let point = restorePoint {
            CGWarpMouseCursorPosition(point)
        }
        if cursorHidden {
            CGDisplayShowCursor(kCGNullDirectDisplay)
            CGDisplayShowCursor(CGMainDisplayID())
            cursorHidden = false
            DispatchQueue.main.async {
                NSCursor.unhide()
                NSCursor.arrow.set()
            }
        }
        if let point = restorePoint {
            CGEvent(
                mouseEventSource: nil,
                mouseType: .mouseMoved,
                mouseCursorPosition: point,
                mouseButton: .left
            )?.post(tap: .cghidEventTap)
        }
    }

    private func buildTargetsLocked() -> [SharedKmTarget] {
        deviceStates.map { deviceId, state in
            let edge = Self.edgeFromSavedPlacement(SavedDisplayPlacementStore.load(for: deviceId))
            return SharedKmTarget(
                deviceId: deviceId,
                edge: edge,
                mode: state.mode,
                isExtendedDisplayActive: extendedActiveDevices.contains(deviceId)
            )
        }
    }

    private func isPanicHotkey(_ event: CGEvent) -> Bool {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        return keyCode == 53 && flags.contains(.maskControl) && flags.contains(.maskAlternate)
    }
}

private extension SharedKmCoordinator {
    func mainScreenBounds() -> HostScreenBounds {
        var displayCount: UInt32 = 0
        var displayIds = [CGDirectDisplayID](repeating: 0, count: 8)
        let err = CGGetActiveDisplayList(8, &displayIds, &displayCount)
        guard err == .success, displayCount > 0 else {
            let rect = CGDisplayBounds(CGMainDisplayID())
            return HostScreenBounds(
                minX: Double(rect.minX), minY: Double(rect.minY),
                maxX: Double(rect.maxX), maxY: Double(rect.maxY)
            )
        }
        var unionRect = CGDisplayBounds(displayIds[0])
        for idx in 1..<Int(displayCount) {
            unionRect = unionRect.union(CGDisplayBounds(displayIds[idx]))
        }
        return HostScreenBounds(
            minX: Double(unionRect.minX),
            minY: Double(unionRect.minY),
            maxX: Double(unionRect.maxX),
            maxY: Double(unionRect.maxY)
        )
    }

    static func edgeFromSavedPlacement(
        _ placement: DisplayArrangementGeometry.SavedPlacement?
    ) -> SharedKmEdge {
        switch placement?.edge ?? .right {
        case .left: return .left
        case .right: return .right
        case .top: return .top
        case .bottom: return .bottom
        }
    }
}
