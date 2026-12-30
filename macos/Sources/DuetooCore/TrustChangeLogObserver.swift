import Foundation

/// Writes one short line per ``TrustChange`` so hardware checks can assert on
/// the log. Device ids are truncated to 4 bytes.
public final class TrustChangeLogObserver: TrustChangeObserver {
    private let sink: (String) -> Void

    public init(sink: @escaping (String) -> Void) {
        self.sink = sink
    }

    public func trustDidChange(_ change: TrustChange) {
        sink(Self.line(for: change))
    }

    /// The log line for a change.
    public static func line(for change: TrustChange) -> String {
        let device = change.deviceId.prefix(4)
            .map { String(format: "%02x", $0) }
            .joined()
        switch change {
        case .forgotten:
            return "trust: forgotten device=\(device)"
        case .permissionChanged(_, let from, let to):
            return "trust: permission device=\(device) from=\(from) to=\(to)"
        case .autoConnectChanged(_, let enabled):
            return "trust: autoconnect device=\(device) enabled=\(enabled)"
        }
    }
}
