import Foundation

/// Opaque id for one receiver socket (host assigns; not on the wire).
public typealias ReceiverID = String

/// Pure stream lifetime policy: when to stop capture / remove the virtual
/// display / close sockets / allow process exit. No AppKit or Network imports.
public struct StreamLifecycle: Equatable {
    public enum Event: Equatable {
        case startRequested
        case receiverReady(ReceiverID)
        case receiverClosed(ReceiverID)
        case receiverTimedOut(ReceiverID)
        case stopRequested
        case hostTerminating
    }

    public enum Effect: Equatable {
        case stopCapture
        case removeVirtualDisplay
        case closeReceiverSockets
        case keepListening
        case allowExit
        /// Force an IDR so a mid-stream joiner can decode immediately.
        case requestKeyframe
    }

    private var isStreaming = false
    private var readyReceivers: Set<ReceiverID> = []

    public init() {}

    public mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case .startRequested:
            isStreaming = true
            return []
        case .receiverReady(let id):
            readyReceivers.insert(id)
            // Mid-stream joiners otherwise wait forever on P-frames only.
            return isStreaming ? [.requestKeyframe] : []
        case .receiverClosed(let id):
            return receiverGone(id)
        case .receiverTimedOut(let id):
            return receiverGone(id)
        case .stopRequested:
            return stopStreamingEffects(closeSockets: true)
        case .hostTerminating:
            return hostTerminatingEffects()
        }
    }

    private mutating func receiverGone(_ id: ReceiverID) -> [Effect] {
        let wasReady = readyReceivers.remove(id) != nil
        guard isStreaming, wasReady, readyReceivers.isEmpty else {
            return []
        }
        return stopStreamingEffects(closeSockets: false)
    }

    private mutating func stopStreamingEffects(closeSockets: Bool) -> [Effect] {
        guard isStreaming else { return [] }
        isStreaming = false
        readyReceivers.removeAll()
        var effects: [Effect] = [.stopCapture, .removeVirtualDisplay]
        if closeSockets {
            effects.append(.closeReceiverSockets)
        }
        effects.append(.keepListening)
        return effects
    }

    private mutating func hostTerminatingEffects() -> [Effect] {
        var effects: [Effect] = []
        if isStreaming {
            isStreaming = false
            readyReceivers.removeAll()
            effects.append(contentsOf: [
                .stopCapture,
                .removeVirtualDisplay,
                .closeReceiverSockets
            ])
        }
        effects.append(.allowExit)
        return effects
    }
}
