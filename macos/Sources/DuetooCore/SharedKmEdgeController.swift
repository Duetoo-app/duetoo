import Foundation

/// Host display bounds in top-left screen coordinates for Spec 026 edge crossing.
public struct HostScreenBounds: Equatable, Sendable {
    public let minX: Double
    public let minY: Double
    public let maxX: Double
    public let maxY: Double

    public var width: Double { max(1, maxX - minX) }
    public var height: Double { max(1, maxY - minY) }

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }
}

/// Configured Android target arranged along one edge of the host screen (Spec 026 D3=A / D4=A).
public struct SharedKmTarget: Equatable, Sendable {
    public let deviceId: Data
    public let edge: SharedKmEdge
    public let mode: SharedKmMode
    public let isExtendedDisplayActive: Bool
    public let sensitivity: Double

    public init(
        deviceId: Data,
        edge: SharedKmEdge,
        mode: SharedKmMode,
        isExtendedDisplayActive: Bool = false,
        sensitivity: Double = 60.0
    ) {
        self.deviceId = deviceId
        self.edge = edge
        self.mode = mode
        self.isExtendedDisplayActive = isExtendedDisplayActive
        self.sensitivity = sensitivity
    }
}

public enum SharedKmEdgeState: Equatable, Sendable {
    case onHost
    case arming(deviceId: Data, edge: SharedKmEdge, sinceMs: UInt64, accumulatedPush: Double)
    case onDevice(deviceId: Data, edge: SharedKmEdge, normX: Double, normY: Double)
}

public enum SharedKmEdgeEffect: Equatable, Sendable {
    case captureHostInput(lockX: Double, lockY: Double)
    case releaseHostInput(restoreX: Double, restoreY: Double)
    case sendEnter(deviceId: Data, enter: SharedKmEnter)
    case sendLeave(deviceId: Data, leave: SharedKmLeave)
    case sendPointer(deviceId: Data, event: SharedKmPointerEvent)
}

/// Pure, deterministic edge-crossing state machine for Spec 026 (D1=A, D3=A, D4=A).
public final class SharedKmEdgeController {
    public private(set) var state: SharedKmEdgeState = .onHost
    public let dwellThresholdMs: UInt64
    public let pushThresholdPx: Double

    public init(dwellThresholdMs: UInt64 = 120, pushThresholdPx: Double = 24.0) {
        self.dwellThresholdMs = dwellThresholdMs
        self.pushThresholdPx = pushThresholdPx
    }

    // swiftlint:disable:next function_parameter_count
    public func onHostMouseMoved(
        x: Double,
        y: Double,
        deltaX: Double,
        deltaY: Double,
        nowMs: UInt64,
        screen: HostScreenBounds,
        targets: [SharedKmTarget]
    ) -> [SharedKmEdgeEffect] {
        switch state {
        case .onHost, .arming:
            return handleHostEdge(
                x: x, y: y, deltaX: deltaX, deltaY: deltaY,
                nowMs: nowMs, screen: screen, targets: targets
            )
        case let .onDevice(deviceId, edge, normX, normY):
            let sensitivity = targets.first(where: { $0.deviceId == deviceId })?.sensitivity ?? 60.0
            return handleDeviceMove(
                deviceId: deviceId, edge: edge, normX: normX, normY: normY,
                deltaX: deltaX, deltaY: deltaY, nowMs: nowMs,
                screen: screen, sensitivity: sensitivity
            )
        }
    }

    public func forceReturn(
        reason: SharedKmLeaveReason,
        screen: HostScreenBounds,
        notifyPeer: Bool = true
    ) -> [SharedKmEdgeEffect] {
        guard case let .onDevice(deviceId, edge, normX, normY) = state else {
            state = .onHost
            return []
        }
        state = .onHost
        let exitNorm = exitNormFor(edge: edge, normX: normX, normY: normY)
        let restore = restorePoint(edge: edge, exitNorm: exitNorm, screen: screen)
        var effects: [SharedKmEdgeEffect] = []
        if notifyPeer {
            effects.append(
                .sendLeave(
                    deviceId: deviceId,
                    leave: SharedKmLeave(edge: edge, exitNorm: exitNorm, reason: reason)
                )
            )
        }
        effects.append(.releaseHostInput(restoreX: restore.x, restoreY: restore.y))
        return effects
    }

    public func activeDeviceId() -> Data? {
        if case .onDevice(let id, _, _, _) = state { return id }
        return nil
    }

    public func currentCursorNorm() -> (x: UInt16, y: UInt16)? {
        guard case let .onDevice(_, _, normX, normY) = state else { return nil }
        return (clampNorm(normX), clampNorm(normY))
    }

    // swiftlint:disable:next function_parameter_count
    private func handleHostEdge(
        x: Double,
        y: Double,
        deltaX: Double,
        deltaY: Double,
        nowMs: UInt64,
        screen: HostScreenBounds,
        targets: [SharedKmTarget]
    ) -> [SharedKmEdgeEffect] {
        guard let hit = matchingTarget(x: x, y: y, deltaX: deltaX, deltaY: deltaY, screen: screen, targets: targets)
        else {
            state = .onHost
            return []
        }
        let push = (hit.edge == .left || hit.edge == .right) ? abs(deltaX) : abs(deltaY)
        let sinceMs: UInt64
        let totalPush: Double
        if case let .arming(prevId, prevEdge, prevSince, prevPush) = state,
           prevId == hit.deviceId, prevEdge == hit.edge {
            sinceMs = prevSince
            totalPush = prevPush + push
        } else {
            sinceMs = nowMs
            totalPush = push
        }
        let elapsed = nowMs >= sinceMs ? (nowMs - sinceMs) : 0
        if elapsed < dwellThresholdMs && totalPush < pushThresholdPx {
            state = .arming(deviceId: hit.deviceId, edge: hit.edge, sinceMs: sinceMs, accumulatedPush: totalPush)
            return []
        }
        let entryNorm = entryNormFor(edge: hit.edge, x: x, y: y, screen: screen)
        let start = initialDeviceNorm(edge: hit.edge, entryNorm: entryNorm)
        state = .onDevice(deviceId: hit.deviceId, edge: hit.edge, normX: start.x, normY: start.y)
        return [
            .captureHostInput(lockX: x, lockY: y),
            .sendEnter(
                deviceId: hit.deviceId,
                enter: SharedKmEnter(edge: hit.edge, entryNorm: entryNorm, cursorVisible: true)
            )
        ]
    }

    // swiftlint:disable:next function_parameter_count
    private func handleDeviceMove(
        deviceId: Data,
        edge: SharedKmEdge,
        normX: Double,
        normY: Double,
        deltaX: Double,
        deltaY: Double,
        nowMs: UInt64,
        screen: HostScreenBounds,
        sensitivity: Double
    ) -> [SharedKmEdgeEffect] {
        let nextX = normX + deltaX * sensitivity
        let nextY = normY + deltaY * sensitivity
        if crossedReturnEdge(edge: edge, nextX: nextX, nextY: nextY) {
            return forceReturn(reason: .edgeReturn, screen: screen, notifyPeer: true)
        }
        let clampedX = min(max(nextX, 0.0), 65535.0)
        let clampedY = min(max(nextY, 0.0), 65535.0)
        state = .onDevice(deviceId: deviceId, edge: edge, normX: clampedX, normY: clampedY)
        let dxI16 = Int16(max(-1000, min(1000, Int(deltaX.rounded()))))
        let dyI16 = Int16(max(-1000, min(1000, Int(deltaY.rounded()))))
        return [
            .sendPointer(
                deviceId: deviceId,
                event: SharedKmPointerEvent(
                    action: .move,
                    normX: clampNorm(clampedX),
                    normY: clampNorm(clampedY),
                    deltaX: dxI16,
                    deltaY: dyI16,
                    timestampMs: UInt32(truncatingIfNeeded: nowMs)
                )
            )
        ]
    }

    // swiftlint:disable:next function_parameter_count
    private func matchingTarget(
        x: Double,
        y: Double,
        deltaX: Double,
        deltaY: Double,
        screen: HostScreenBounds,
        targets: [SharedKmTarget]
    ) -> SharedKmTarget? {
        for target in targets where target.mode.isReady && !target.isExtendedDisplayActive {
            switch target.edge {
            case .left where x <= screen.minX + 1 && deltaX < 0: return target
            case .right where x >= screen.maxX - 1 && deltaX > 0: return target
            case .top where y <= screen.minY + 1 && deltaY < 0: return target
            case .bottom where y >= screen.maxY - 1 && deltaY > 0: return target
            default: continue
            }
        }
        return nil
    }

    private func crossedReturnEdge(edge: SharedKmEdge, nextX: Double, nextY: Double) -> Bool {
        switch edge {
        case .right: return nextX < 0
        case .left: return nextX > 65535
        case .top: return nextY > 65535
        case .bottom: return nextY < 0
        }
    }

    private func entryNormFor(edge: SharedKmEdge, x: Double, y: Double, screen: HostScreenBounds) -> UInt16 {
        let ratio = (edge == .left || edge == .right)
            ? (y - screen.minY) / screen.height
            : (x - screen.minX) / screen.width
        return clampNorm(ratio * 65535.0)
    }

    private func initialDeviceNorm(edge: SharedKmEdge, entryNorm: UInt16) -> (x: Double, y: Double) {
        let pos = Double(entryNorm)
        switch edge {
        case .right: return (0.0, pos)
        case .left: return (65535.0, pos)
        case .top: return (pos, 65535.0)
        case .bottom: return (pos, 0.0)
        }
    }

    private func exitNormFor(edge: SharedKmEdge, normX: Double, normY: Double) -> UInt16 {
        (edge == .left || edge == .right) ? clampNorm(normY) : clampNorm(normX)
    }

    private func restorePoint(
        edge: SharedKmEdge,
        exitNorm: UInt16,
        screen: HostScreenBounds
    ) -> (x: Double, y: Double) {
        let ratio = Double(exitNorm) / 65535.0
        switch edge {
        case .right: return (screen.maxX - 4, screen.minY + ratio * screen.height)
        case .left: return (screen.minX + 4, screen.minY + ratio * screen.height)
        case .top: return (screen.minX + ratio * screen.width, screen.minY + 4)
        case .bottom: return (screen.minX + ratio * screen.width, screen.maxY - 4)
        }
    }

    private func clampNorm(_ value: Double) -> UInt16 {
        UInt16(min(max(value.rounded(), 0.0), 65535.0))
    }
}
