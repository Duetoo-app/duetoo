import Foundation

/// Pure rules for when the Mac pasteboard poller runs (Spec 022 T-22-13).
public enum ClipboardPollingPolicy {
    /// Timer runs only while ≥ 1 connected device qualifies for Mac→device send.
    public static func shouldRunTimer(
        paused: Bool,
        // swiftlint:disable:next large_tuple
        devices: [(mode: ClipboardMode, peerAccepting: Bool, blocked: Bool)]
    ) -> Bool {
        guard !paused else { return false }
        return devices.contains {
            $0.mode.includesMacToDevice && $0.peerAccepting && !$0.blocked
        }
    }

    /// `changeCount` unchanged ⇒ do not snapshot contents.
    public static func shouldReadContents(
        previousChangeCount: Int?,
        currentChangeCount: Int
    ) -> Bool {
        previousChangeCount != currentChangeCount
    }

    /// Types are inspected before the string is read.
    public static func shouldReadString(
        afterTypePrecheck skip: ClipboardSkipReason?
    ) -> Bool {
        skip == nil
    }
}
