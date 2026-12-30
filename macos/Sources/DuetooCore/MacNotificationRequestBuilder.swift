import CryptoKit
import Foundation

/// Interruption level without UserNotifications (Spec 023 §4.2).
public enum MacNotificationInterruptionLevel: Equatable, Sendable {
    case active
    case passive
}

/// Pure value the adapter turns into a `UNNotificationRequest`.
public struct MacNotificationRequest: Equatable, Sendable {
    public var identifier: String
    public var threadIdentifier: String
    public var title: String
    public var subtitle: String
    public var body: String
    public var interruptionLevel: MacNotificationInterruptionLevel
    public var iconHash: Data?
    public var categoryId: String
    public var summaryArgument: String
    public var userInfo: [String: String]

    public init(
        identifier: String,
        threadIdentifier: String,
        title: String,
        subtitle: String,
        body: String,
        interruptionLevel: MacNotificationInterruptionLevel,
        iconHash: Data? = nil,
        categoryId: String = "duetoo.android",
        summaryArgument: String = "",
        userInfo: [String: String] = [:]
    ) {
        self.identifier = identifier
        self.threadIdentifier = threadIdentifier
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.interruptionLevel = interruptionLevel
        self.iconHash = iconHash
        self.categoryId = categoryId
        self.summaryArgument = summaryArgument
        self.userInfo = userInfo
    }
}

/// App metadata known from `APP_INFO`.
public struct NotificationAppInfo: Equatable, Sendable {
    public var appId: UInt16
    public var packageName: String
    public var label: String
    public var iconHash: Data

    public init(
        appId: UInt16,
        packageName: String,
        label: String,
        iconHash: Data
    ) {
        self.appId = appId
        self.packageName = packageName
        self.label = label
        self.iconHash = iconHash
    }
}

/// Maps POST + app + device + prefs → `MacNotificationRequest`.
public enum MacNotificationRequestBuilder {
    public static let redactedBody = "Notification"
    public static let categoryId = "duetoo.android"

    // swiftlint:disable:next function_parameter_count
    public static func build(
        notifId: UInt64,
        flags: AndroidNotificationPostFlags,
        title: String,
        text: String,
        app: NotificationAppInfo,
        deviceId: Data,
        deviceName: String,
        preview: NotificationPreviewMode
    ) -> MacNotificationRequest {
        let deviceHex = hex(deviceId)
        let notifHex = String(format: "%016llx", notifId)
        let identifier =
            "duetoo.android.\(deviceHex).\(notifHex)"
        let thread = "\(deviceHex).\(app.packageName)"
        let subtitle = "\(app.label) · \(deviceName)"

        let cleanTitle = NotificationSanitizer.sanitizeTitle(title)
        let cleanBody = NotificationSanitizer.sanitizeBody(text)

        let titleOut: String
        let bodyOut: String
        switch preview {
        case .always:
            titleOut = cleanTitle.isEmpty ? app.label : cleanTitle
            bodyOut = cleanBody
        case .hideContent:
            titleOut = app.label
            bodyOut = redactedBody
        case .appNameOnly:
            titleOut = app.label
            bodyOut = ""
        }

        let passive = flags.contains(.catchUp)
            || flags.contains(.silent)
            || flags.contains(.update)
        let level: MacNotificationInterruptionLevel =
            passive ? .passive : .active

        let icon: Data? = app.iconHash.contains(where: { $0 != 0 })
            ? app.iconHash
            : nil

        return MacNotificationRequest(
            identifier: identifier,
            threadIdentifier: thread,
            title: titleOut,
            subtitle: subtitle,
            body: bodyOut,
            interruptionLevel: level,
            iconHash: icon,
            categoryId: categoryId,
            summaryArgument: app.label,
            userInfo: [
                "deviceId": deviceHex,
                "notifId": notifHex,
                "package": app.packageName
            ]
        )
    }

    public static func contentHash(
        title: String,
        text: String,
        flags: AndroidNotificationPostFlags
    ) -> Data {
        var data = Data(title.utf8)
        data.append(0)
        data.append(Data(text.utf8))
        data.append(0)
        data.appendBigEndian(flags.rawValue)
        return Data(SHA256.hash(data: data))
    }

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
