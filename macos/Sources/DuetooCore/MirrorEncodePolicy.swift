import Foundation

/// Spec 016 Phase D — Mirror peers get per-session encode (not covering).
public enum MirrorEncodePolicy {
    /// When true, each Mirror peer uses `DisplaySourceID.mirror(deviceId:)`
    /// sized to that peer's plan. When false, legacy covering on primaryMirror.
    /// Spec 016 Phase D default is `true`. Tests may override.
    public static var perSessionEncode = true

    public static func sourceId(
        for deviceId: Data,
        mode: DisplayMode
    ) -> DisplaySourceID {
        switch mode {
        case .extend:
            return .extend(deviceId: deviceId)
        case .mirror:
            if perSessionEncode {
                return .mirror(deviceId: deviceId)
            }
            return .primaryMirror
        }
    }
}
