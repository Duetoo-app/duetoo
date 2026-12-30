import Foundation

/// Content-free indicator events (Spec 022 §2.8). Never carries clipboard text.
public enum ClipboardIndicatorEvent: Equatable, Sendable {
    case synced(direction: ClipboardDirection, byteCount: Int)
    case skipped(ClipboardSkipReason)
    case result(ClipboardResultCode)
    case channelUnavailable
    case blockedByMacOS
    case paused
    case mode(ClipboardMode)
}

public enum ClipboardDirection: Equatable, Sendable {
    case macToDevice
    case deviceToMac
}

/// Short menu / toast copy with no content.
public enum ClipboardIndicatorCopy {
    public static func line(for event: ClipboardIndicatorEvent) -> String {
        switch event {
        case .synced(let direction, let byteCount):
            let dir = direction == .macToDevice ? "Mac → device" : "Device → Mac"
            return "Last: \(dir), \(formatBytes(byteCount))"
        case .skipped(.sensitive):
            return "Last: skipped (sensitive)"
        case .skipped(.tooLarge):
            return "Last: too large"
        case .skipped(.empty), .skipped(.notPlainText), .skipped(.fileCopy),
             .skipped(.ownWrite), .skipped(.contentEqual):
            return "Last: skipped"
        case .result(.writeFailed):
            return "Last: device could not apply"
        case .result(.unavailable), .blockedByMacOS:
            return "Blocked by macOS"
        case .result(let code):
            return "Last: \(String(describing: code))"
        case .channelUnavailable:
            return "Clipboard: channel unavailable"
        case .paused:
            return "Clipboard: paused"
        case .mode(let mode):
            return "Clipboard: \(mode.label)"
        }
    }

    private static func formatBytes(_ count: Int) -> String {
        if count < 1024 { return "\(count) B" }
        let kb = Double(count) / 1024.0
        return String(format: "%.1f KB", kb)
    }
}
