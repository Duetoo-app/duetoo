import Foundation

/// Host HEVC encode availability (Spec 016 Phase C).
///
/// Apple Silicon Macs can HW-encode HEVC via VideoToolbox. Intel hosts fall
/// back to AVC. Overridable in tests via `override`.
public enum HostHevcSupport {
    /// Test override; `nil` uses the platform default.
    public static var override: Bool?

    public static var isAvailable: Bool {
        if let override { return override }
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }
}
