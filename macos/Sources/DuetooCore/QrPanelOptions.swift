import Foundation

/// Live pairing-panel toggles applied at QR / code approval (FR-088, FR-093–095).
public struct QrPanelOptions: Equatable, Sendable {
    public var permission: DevicePermission
    public var remember: Bool
    public var startStreamingImmediately: Bool

    public init(
        permission: DevicePermission = .viewOnly,
        remember: Bool = true,
        startStreamingImmediately: Bool = true
    ) {
        self.permission = permission
        self.remember = remember
        self.startStreamingImmediately = startStreamingImmediately
    }

    public static let `default` = QrPanelOptions()
}
