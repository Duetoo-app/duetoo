import Foundation

/// Spec 060 — Pure deterministic Desktop Reconnect state machine.
/// Never auto-forgets a paired device on network errors or timeouts.
public enum WakeReconnectState: Equatable, Sendable {
    case idle
    case searching(requestId: String)
    case awaitingApproval(requestId: String)
    case connecting(requestId: String)
    case declined
    case timedOut
    case unreachable
    case appNotInstalled
    case pairingReset
    case forgottenByPeer
    case busyWithOtherHost

    public var isInFlight: Bool {
        switch self {
        case .searching, .awaitingApproval, .connecting:
            return true
        default:
            return false
        }
    }

    public var activeRequestId: String? {
        switch self {
        case .searching(let id), .awaitingApproval(let id), .connecting(let id):
            return id
        default:
            return nil
        }
    }
}

public enum WakeReconnectEvent: Equatable, Sendable {
    case start(requestId: String)
    case receivedAck(requestId: String, autoApproved: Bool)
    case receivedNack(requestId: String, reason: WakeNackReason)
    case receivedDecision(requestId: String, decision: WakeDecision)
    case usbAppNotInstalled(requestId: String)
    case ackTimedOut(requestId: String)
    case decisionTimedOut(requestId: String)
    case connectTimedOut(requestId: String)
    case tcpConnected
    case cancel
}

public enum WakeReconnectStateMachine {
    public static func reduce(
        state: WakeReconnectState,
        event: WakeReconnectEvent
    ) -> WakeReconnectState {
        switch event {
        case .start(let requestId):
            return state.isInFlight ? state : .searching(requestId: requestId)
        case .receivedAck(let requestId, let autoApproved):
            return reduceAck(state: state, requestId: requestId, autoApproved: autoApproved)
        case .receivedNack(let requestId, let reason):
            return reduceNack(state: state, requestId: requestId, reason: reason)
        case .receivedDecision(let requestId, let decision):
            return reduceDecision(state: state, requestId: requestId, decision: decision)
        case .usbAppNotInstalled(let requestId):
            return matchesSearching(state, requestId) ? .appNotInstalled : state
        case .ackTimedOut(let requestId):
            return matchesSearching(state, requestId) ? .unreachable : state
        case .decisionTimedOut(let requestId):
            return reduceTimeout(state: state, requestId: requestId, isConnect: false)
        case .connectTimedOut(let requestId):
            return reduceTimeout(state: state, requestId: requestId, isConnect: true)
        case .tcpConnected, .cancel:
            return .idle
        }
    }

    private static func reduceTimeout(
        state: WakeReconnectState,
        requestId: String,
        isConnect: Bool
    ) -> WakeReconnectState {
        if isConnect, case .connecting(let activeId) = state, activeId == requestId {
            return .unreachable
        }
        if !isConnect, case .awaitingApproval(let activeId) = state, activeId == requestId {
            return .timedOut
        }
        return state
    }

    private static func matchesSearching(_ state: WakeReconnectState, _ requestId: String) -> Bool {
        if case .searching(let activeId) = state { return activeId == requestId }
        return false
    }

    private static func reduceAck(
        state: WakeReconnectState,
        requestId: String,
        autoApproved: Bool
    ) -> WakeReconnectState {
        guard matchesSearching(state, requestId) else { return state }
        return autoApproved ? .connecting(requestId: requestId) : .awaitingApproval(requestId: requestId)
    }

    private static func reduceNack(
        state: WakeReconnectState,
        requestId: String,
        reason: WakeNackReason
    ) -> WakeReconnectState {
        guard state.activeRequestId == requestId else { return state }
        return reason == .busy ? .busyWithOtherHost : .pairingReset
    }

    private static func reduceDecision(
        state: WakeReconnectState,
        requestId: String,
        decision: WakeDecision
    ) -> WakeReconnectState {
        guard state.activeRequestId == requestId else { return state }
        switch decision {
        case .allow: return .connecting(requestId: requestId)
        case .declined: return .declined
        case .forgotten: return .forgottenByPeer
        }
    }
}
