import Foundation

/// Pure Mac-side cast session (Spec 024 §3.4). Effects out; no AppKit.
public struct ReverseCastSession: Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case asking(streamId: UInt32, request: CastRequest, deadlineMs: Int)
        case accepted(streamId: UInt32, acceptDeadlineMs: Int)
        case live(streamId: UInt32, config: CastConfig)
        case ended(reason: UInt16)
    }

    public enum Effect: Equatable, Sendable {
        case promptUser
        case sendAccept(CastAccept)
        case sendDecline(UInt16)
        case sendStop(UInt16)
        case sendKeyframeRequest(ReverseCastKeyframeReason)
        case grantCredit(UInt32)
        case withholdCredit
        case openWindow
        case updateWindow(CastConfig)
        case presentFrame(CastFrameAssembler.AccessUnit)
        case showState(ReverseCastLiveState)
        case closeWindow
        case suspendLocalVideo(Bool)
    }

    public static let askTimeoutMs = 30_000
    public static let acceptTimeoutMs = 90_000
    public static let keyframeMinIntervalMs = 500
    public static let decodeErrorLimit = 5
    public static let decodeErrorWindowMs = 10_000
    public static let creditBacklogFrames = 3
    public static let defaultCreditGrant: UInt32 = 2 * 1024 * 1024

    public private(set) var state: State = .idle
    public private(set) var assembler = CastFrameAssembler()
    private var lastKeyframeRequestMs: Int = .min
    private var decodeErrors: [(atMs: Int, count: Int)] = []
    private var decodeBacklogFrames: Int = 0
    private var endedReason: UInt16?

    public init() {}

    public mutating func handleRequest(
        streamId: UInt32,
        request: CastRequest,
        consent: CastConsentPolicy.Decision,
        accept: CastAccept,
        nowMs: Int
    ) -> [Effect] {
        guard case .idle = state else {
            return [.sendDecline(ReverseCastReason.viewerBusy)]
        }
        switch consent {
        case .deny(let reason):
            return [.sendDecline(reason)]
        case .ask:
            state = .asking(
                streamId: streamId,
                request: request,
                deadlineMs: nowMs + Self.askTimeoutMs
            )
            return [.promptUser]
        case .allow:
            return acceptRequest(
                streamId: streamId,
                accept: accept,
                nowMs: nowMs
            )
        }
    }

    public mutating func userShow(
        accept: CastAccept,
        remember: Bool,
        nowMs: Int
    ) -> (effects: [Effect], remember: Bool) {
        guard case .asking(let streamId, _, _) = state else {
            return ([], false)
        }
        return (acceptRequest(streamId: streamId, accept: accept, nowMs: nowMs), remember)
    }

    public mutating func userDecline(nowMs: Int) -> [Effect] {
        guard case .asking(let streamId, _, _) = state else { return [] }
        return end(
            streamId: streamId,
            reason: ReverseCastReason.declinedByUser,
            sendDecline: true
        )
    }

    public mutating func tick(nowMs: Int) -> [Effect] {
        switch state {
        case .asking(let streamId, _, let deadline) where nowMs >= deadline:
            return end(
                streamId: streamId,
                reason: ReverseCastReason.declinedByUser,
                sendDecline: true
            )
        case .accepted(let streamId, let deadline) where nowMs >= deadline:
            return end(
                streamId: streamId,
                reason: ReverseCastReason.acceptTimeout,
                sendStop: true
            )
        default:
            return []
        }
    }

    public mutating func handleConfig(
        _ config: CastConfig,
        nowMs: Int
    ) -> [Effect] {
        switch state {
        case .accepted(let streamId, _), .live(let streamId, _):
            assembler.noteConfig(seq: config.configSeq)
            state = .live(streamId: streamId, config: config)
            lastKeyframeRequestMs = nowMs
            return [
                .updateWindow(config),
                .sendKeyframeRequest(.start)
            ]
        default:
            return []
        }
    }

    public mutating func handleFrame(
        header: CastFrameHeader,
        data: Data,
        nowMs: Int
    ) -> [Effect] {
        guard case .live(let streamId, _) = state else { return [] }
        switch assembler.push(header: header, data: data) {
        case .needMore:
            return creditEffects()
        case .frame(let unit):
            var effects: [Effect] = [.presentFrame(unit)]
            effects.append(contentsOf: creditEffects())
            return effects
        case .violation:
            var effects = requestKeyframe(streamId: streamId, reason: .decodeError, nowMs: nowMs)
            effects.append(contentsOf: creditEffects())
            return effects
        }
    }

    public mutating func handleState(_ live: ReverseCastLiveState) -> [Effect] {
        guard case .live = state else { return [] }
        return [.showState(live)]
    }

    public mutating func handleStop(reason: UInt16) -> [Effect] {
        guard let streamId = activeStreamId else { return [] }
        return end(streamId: streamId, reason: reason)
    }

    public mutating func windowClosed() -> [Effect] {
        guard let streamId = activeStreamId else { return [] }
        return end(
            streamId: streamId,
            reason: ReverseCastReason.viewerClosed,
            sendStop: true
        )
    }

    public mutating func sessionClosed() -> [Effect] {
        guard let streamId = activeStreamId else {
            state = .idle
            return []
        }
        return end(
            streamId: streamId,
            reason: ReverseCastReason.sessionEnded
        )
    }

    public mutating func noteDecodeError(nowMs: Int) -> [Effect] {
        guard case .live(let streamId, _) = state else { return [] }
        decodeErrors.append((nowMs, 1))
        decodeErrors.removeAll { nowMs - $0.atMs > Self.decodeErrorWindowMs }
        let total = decodeErrors.reduce(0) { $0 + $1.count }
        if total >= Self.decodeErrorLimit {
            return end(
                streamId: streamId,
                reason: ReverseCastReason.decoderFailed,
                sendStop: true
            )
        }
        return requestKeyframe(streamId: streamId, reason: .decodeError, nowMs: nowMs)
    }

    public mutating func setDecodeBacklog(_ frames: Int) {
        decodeBacklogFrames = max(0, frames)
    }

    public mutating func handleLocalSuspend(_ suspended: Bool) -> [Effect] {
        [.suspendLocalVideo(suspended)]
    }

    private mutating func acceptRequest(
        streamId: UInt32,
        accept: CastAccept,
        nowMs: Int
    ) -> [Effect] {
        state = .accepted(
            streamId: streamId,
            acceptDeadlineMs: nowMs + Self.acceptTimeoutMs
        )
        return [
            .sendAccept(accept),
            .grantCredit(Self.defaultCreditGrant),
            .openWindow
        ]
    }

    private mutating func end(
        streamId: UInt32,
        reason: UInt16,
        sendDecline: Bool = false,
        sendStop: Bool = false
    ) -> [Effect] {
        state = .ended(reason: reason)
        assembler.reset()
        endedReason = reason
        var effects: [Effect] = []
        if sendDecline {
            effects.append(.sendDecline(reason))
        }
        if sendStop {
            effects.append(.sendStop(reason))
        }
        effects.append(.closeWindow)
        state = .idle
        return effects
    }

    private mutating func requestKeyframe(
        streamId: UInt32,
        reason: ReverseCastKeyframeReason,
        nowMs: Int
    ) -> [Effect] {
        if nowMs - lastKeyframeRequestMs < Self.keyframeMinIntervalMs {
            return []
        }
        lastKeyframeRequestMs = nowMs
        return [.sendKeyframeRequest(reason)]
    }

    private func creditEffects() -> [Effect] {
        if decodeBacklogFrames >= Self.creditBacklogFrames {
            return [.withholdCredit]
        }
        return [.grantCredit(UInt32(CastFrameHeader.size + CastFrameHeader.maxFragmentData))]
    }

    private var activeStreamId: UInt32? {
        switch state {
        case .asking(let id, _, _), .accepted(let id, _), .live(let id, _):
            return id
        default:
            return nil
        }
    }
}
