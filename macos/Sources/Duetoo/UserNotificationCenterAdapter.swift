import DuetooCore
import Foundation
import UserNotifications

/// Thin adapter over `UNUserNotificationCenter` (Spec 023 §4.2 / FR-023-61).
///
/// Call sites must check ``NotificationAvailability`` first: invoking
/// `UNUserNotificationCenter.current()` outside an app bundle crashes.
final class UserNotificationCenterAdapter: NSObject, MacNotificationCenter {
    static let categoryId = MacNotificationRequestBuilder.categoryId
    static let muteActionId = "duetoo.android.mute"
    static let dismissPhoneActionId = "duetoo.android.dismissPhone"

    private let center: UNUserNotificationCenter
    private let iconCache: NotificationIconCache
    var onMutePackage: ((String, Data) -> Void)?
    var onDismissOnPhone: ((UInt64) -> Void)?

    init(
        center: UNUserNotificationCenter = .current(),
        iconCache: NotificationIconCache = NotificationIconCache()
    ) {
        self.center = center
        self.iconCache = iconCache
        super.init()
        self.center.delegate = self
        registerCategories()
    }

    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    func authorizationStatus() -> MacNotificationAuthorizationStatus {
        var status = MacNotificationAuthorizationStatus.notDetermined
        let semaphore = DispatchSemaphore(value: 0)
        center.getNotificationSettings { settings in
            status = Self.map(settings.authorizationStatus)
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 1)
        return status
    }

    func add(_ request: MacNotificationRequest) {
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.subtitle = request.subtitle
        content.body = request.body
        content.threadIdentifier = request.threadIdentifier
        content.categoryIdentifier = request.categoryId
        content.summaryArgument = request.summaryArgument
        content.userInfo = request.userInfo
        content.sound = nil
        switch request.interruptionLevel {
        case .active:
            content.interruptionLevel = .active
        case .passive:
            content.interruptionLevel = .passive
        }
        if let hash = request.iconHash,
           let url = iconCache.fileURL(forHash: hash) {
            if let attachment = try? UNNotificationAttachment(
                identifier: hash.map { String(format: "%02x", $0) }.joined(),
                url: url,
                options: nil
            ) {
                content.attachments = [attachment]
            }
        }
        let unRequest = UNNotificationRequest(
            identifier: request.identifier,
            content: content,
            trigger: nil
        )
        center.add(unRequest) { error in
            if let error {
                DuetooLog.log("UNUserNotificationCenter add failed: \(error.localizedDescription)")
            }
        }
    }

    func removeDelivered(ids: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func deliveredIds() -> [String] {
        var ids: [String] = []
        let semaphore = DispatchSemaphore(value: 0)
        center.getDeliveredNotifications { notes in
            ids = notes.map(\.request.identifier)
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 1)
        return ids
    }

    func cacheIcon(hash: Data, png: Data) {
        iconCache.store(hash: hash, png: png)
    }

    private func registerCategories() {
        let mute = UNNotificationAction(
            identifier: Self.muteActionId,
            title: "Mute app",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryId,
            actions: [mute],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "Android notification",
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])
    }

    private static func map(
        _ status: UNAuthorizationStatus
    ) -> MacNotificationAuthorizationStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorized
        case .provisional: return .provisional
        case .ephemeral: return .ephemeral
        @unknown default: return .notDetermined
        }
    }
}

extension UserNotificationCenterAdapter: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let package = info["package"] as? String
        let deviceHex = info["deviceId"] as? String
        let deviceId = deviceHex.flatMap { Data(hexString: $0) }
        switch response.actionIdentifier {
        case Self.muteActionId:
            if let package, let deviceId {
                onMutePackage?(package, deviceId)
            }
            center.removeDeliveredNotifications(
                withIdentifiers: [response.notification.request.identifier]
            )
        case UNNotificationDismissActionIdentifier:
            break
        default:
            center.removeDeliveredNotifications(
                withIdentifiers: [response.notification.request.identifier]
            )
        }
        completionHandler()
    }
}

/// Caches re-encoded PNG icons by hash under Application Support.
final class NotificationIconCache {
    private let directory: URL

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            ).first!
            self.directory = base.appendingPathComponent(
                "duetoo-android-icons",
                isDirectory: true
            )
        }
        try? FileManager.default.createDirectory(
            at: self.directory,
            withIntermediateDirectories: true
        )
    }

    func store(hash: Data, png: Data) {
        try? png.write(to: path(forHash: hash), options: .atomic)
    }

    func fileURL(forHash hash: Data) -> URL? {
        let url = path(forHash: hash)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func path(forHash hash: Data) -> URL {
        let name = hash.map { String(format: "%02x", $0) }.joined() + ".png"
        return directory.appendingPathComponent(name)
    }
}

private extension Data {
    init?(hexString: String) {
        let cleaned = hexString.replacingOccurrences(of: " ", with: "")
        guard cleaned.count % 2 == 0 else { return nil }
        var data = Data(capacity: cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else {
                return nil
            }
            data.append(byte)
            index = next
        }
        self = data
    }
}
