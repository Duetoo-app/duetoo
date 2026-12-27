import Foundation

public enum WebcamSessionState: Equatable, Sendable {
    case idle
    case requesting(WebcamRequest)
    case streaming(WebcamAccept, config: WebcamConfig)
    case declined(WebcamDeclineReason)
}

public enum WebcamSessionEffect: Equatable, Sendable {
    case openPreview(WebcamAccept)
    case presentVideoFrame(WebcamVideoFrame)
    case presentAudioFrame(WebcamAudioFrame)
    case showDeclined(WebcamDeclineReason)
    case closePreview(WebcamStopReason)
}

/// Pure host-side state machine for Spec 027 Android Webcam & Mic (`0x0033`).
public final class WebcamSession {
    public private(set) var state: WebcamSessionState = .idle

    public init() {}

    public func beginRequest(_ request: WebcamRequest) -> Bool {
        switch state {
        case .idle, .declined:
            state = .requesting(request)
            return true
        case .requesting, .streaming:
            return false
        }
    }

    public func onAccept(_ accept: WebcamAccept) -> [WebcamSessionEffect] {
        let initialFacing: WebcamFacing
        if case .requesting(let req) = state {
            initialFacing = req.facing
        } else {
            initialFacing = .rear
        }
        state = .streaming(accept, config: WebcamConfig(facing: initialFacing))
        return [.openPreview(accept)]
    }

    public func onDecline(_ reason: WebcamDeclineReason) -> [WebcamSessionEffect] {
        state = .declined(reason)
        return [.showDeclined(reason)]
    }

    public func updateConfig(_ config: WebcamConfig) -> Bool {
        guard case .streaming(let accept, _) = state else { return false }
        state = .streaming(accept, config: config)
        return true
    }

    public func onVideoFrame(_ frame: WebcamVideoFrame) -> [WebcamSessionEffect] {
        guard case .streaming = state else { return [] }
        return [.presentVideoFrame(frame)]
    }

    public func onAudioFrame(_ frame: WebcamAudioFrame) -> [WebcamSessionEffect] {
        guard case .streaming = state else { return [] }
        return [.presentAudioFrame(frame)]
    }

    public func stop(reason: WebcamStopReason) -> [WebcamSessionEffect] {
        guard state != .idle else { return [] }
        state = .idle
        return [.closePreview(reason)]
    }
}
