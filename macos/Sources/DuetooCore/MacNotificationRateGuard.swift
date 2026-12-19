import Foundation

/// Caps delivered Mac notifications per device (Spec 023 §4.3).
public final class MacNotificationRateGuard {
    public static let maxPerMinute = 30
    public static let windowMs = 60_000

    private let now: () -> Int
    private var stamps: [Data: [Int]] = [:]

    public init(now: @escaping () -> Int) {
        self.now = now
    }

    /// Returns true when another delivery is allowed for `deviceId`.
    public func allow(deviceId: Data) -> Bool {
        let t = now()
        let floor = t - Self.windowMs
        var recent = (stamps[deviceId] ?? []).filter { $0 > floor }
        guard recent.count < Self.maxPerMinute else {
            stamps[deviceId] = recent
            return false
        }
        recent.append(t)
        stamps[deviceId] = recent
        return true
    }

    public func reset(deviceId: Data) {
        stamps.removeValue(forKey: deviceId)
    }
}
