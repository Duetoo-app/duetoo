import Foundation

/// Authorization snapshot without importing UserNotifications.
public enum MacNotificationAuthorizationStatus: Equatable, Sendable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral
}

/// Testable seam over `UNUserNotificationCenter` (Spec 023 §9.1).
public protocol MacNotificationCenter: AnyObject {
    func requestAuthorization(completion: @escaping (Bool) -> Void)
    func authorizationStatus() -> MacNotificationAuthorizationStatus
    func add(_ request: MacNotificationRequest)
    func removeDelivered(ids: [String])
    func deliveredIds() -> [String]
}

/// No-op center used when the app adapter is not yet attached.
public final class NullMacNotificationCenter: MacNotificationCenter {
    public init() {}

    public func requestAuthorization(completion: @escaping (Bool) -> Void) {
        completion(false)
    }

    public func authorizationStatus() -> MacNotificationAuthorizationStatus {
        .denied
    }

    public func add(_ request: MacNotificationRequest) {
        _ = request
    }

    public func removeDelivered(ids: [String]) {
        _ = ids
    }

    public func deliveredIds() -> [String] { [] }
}
