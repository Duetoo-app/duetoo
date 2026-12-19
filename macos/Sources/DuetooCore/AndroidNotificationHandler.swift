import Foundation

// swiftlint:disable type_body_length
/// Spec 023 Mac sink for capability `0x0020 NOTIFICATIONS`.
public final class AndroidNotificationHandler: ControlCapabilityHandler {
    public static let capabilityId = ControlCapabilityId.notifications
    public static let maxIconBytes =
        AndroidNotificationParams.defaultMaxIconBytes
    /// O-3 / Decision sheet: Mac → Android dismiss off by default.
    public static let dismissBackEnabled = false

    public let preferences: NotificationPreferences
    public let center: MacNotificationCenter
    public let ledger: DeliveredLedger
    public let rateGuard: MacNotificationRateGuard

    private let deviceName: (Data) -> String
    private let trustRecord: (Data) -> TrustRecord?
    private let availability: () -> NotificationAvailabilityStatus
    private let onAskConsent: ((Data) -> Void)?
    private let onIconValidated: ((Data, Data) -> Void)?

    private var apps: [UInt16: NotificationAppInfo] = [:]
    private var knownIcons: Set<Data> = []
    private var pendingIcons: Set<Data> = []
    private var sourceState = AndroidNotificationSourceState.offByUser
    private var wantCatchUp = false
    private var sessionDeviceId: Data?

    public var descriptor: CapabilityDescriptor {
        var flags: AndroidNotificationParamFlags = [.sink, .icons]
        if Self.dismissBackEnabled {
            flags.insert(.dismissBack)
        }
        let params = AndroidNotificationParams(
            flags: flags,
            maxIconBytes: Self.maxIconBytes
        )
        return CapabilityDescriptor(
            id: Self.capabilityId,
            maxRevision: 1,
            roles: [.send, .receive],
            params: params.encode(),
            priority: .interactive
        )
    }

    public init(
        preferences: NotificationPreferences,
        center: MacNotificationCenter,
        ledger: DeliveredLedger = DeliveredLedger(),
        rateGuard: MacNotificationRateGuard,
        deviceName: @escaping (Data) -> String = { _ in "Device" },
        trustRecord: @escaping (Data) -> TrustRecord? = { _ in nil },
        availability: @escaping () -> NotificationAvailabilityStatus = {
            NotificationAvailability.status()
        },
        onAskConsent: ((Data) -> Void)? = nil,
        onIconValidated: ((Data, Data) -> Void)? = nil
    ) {
        self.preferences = preferences
        self.center = center
        self.ledger = ledger
        self.rateGuard = rateGuard
        self.deviceName = deviceName
        self.trustRecord = trustRecord
        self.availability = availability
        self.onAskConsent = onAskConsent
        self.onIconValidated = onIconValidated
    }

    public static func registerPolicy(
        in registry: ControlPolicyRegistry,
        preferences: NotificationPreferences,
        trustRecord: @escaping (Data) -> TrustRecord?,
        osUsable: @escaping () -> Bool
    ) {
        registry.register(
            capabilityId: capabilityId,
            policy: NotificationFeaturePolicy(
                preferences: preferences,
                trustRecord: trustRecord,
                osUsable: osUsable
            )
        )
    }

    public func sessionDidNegotiate(
        _ capability: NegotiatedCapability,
        context: ControlHandlerContext
    ) {
        _ = capability
        sessionDeviceId = context.deviceId
        let record = trustRecord(context.deviceId)
        let consent = preferences.consent(
            for: context.deviceId,
            record: record
        )
        wantCatchUp = consent == .on
        sendSinkState(context: context)
    }

    public func handle(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        switch message.messageType {
        case AndroidNotificationMessageType.sourceState:
            return handleSourceState(message, context: context)
        case AndroidNotificationMessageType.appInfo:
            return handleAppInfo(message, context: context)
        case AndroidNotificationMessageType.post:
            return handlePost(message, context: context)
        case AndroidNotificationMessageType.remove:
            return handleRemove(message, context: context)
        case AndroidNotificationMessageType.syncEnd:
            return handleSyncEnd(message, context: context)
        case AndroidNotificationMessageType.iconData:
            return handleIconData(message, context: context)
        case AndroidNotificationMessageType.sinkState,
             AndroidNotificationMessageType.iconRequest,
             AndroidNotificationMessageType.dismissRequest:
            sendError(
                AndroidNotificationErrorCode.direction,
                ref: message,
                context: context,
                detail: "direction"
            )
            return .handled
        default:
            return .unsupportedType
        }
    }

    public func streamDidReset(
        streamId: UInt32,
        code: UInt16,
        origin: ControlStreamOrigin
    ) {
        _ = streamId
        _ = code
        _ = origin
    }

    public func stateDidChange(
        _ change: ControlStateChange,
        context: ControlHandlerContext
    ) {
        if case .policy(let allowed) = change, allowed {
            sendSinkState(context: context)
        }
    }

    public func sessionDidClose(_ reason: ControlCloseReason) {
        _ = reason
        apps.removeAll()
        knownIcons.removeAll()
        pendingIcons.removeAll()
        sessionDeviceId = nil
    }

    // MARK: - Message handlers

    private func handleSourceState(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard let decoded = AndroidNotificationMessages.decodeSourceState(
            message.body
        ) else {
            sendError(
                ControlErrorCode.badMessage,
                ref: message,
                context: context,
                detail: "bad_message"
            )
            return .handled
        }
        sourceState = decoded.0
        let record = trustRecord(context.deviceId)
        let consent = preferences.consent(
            for: context.deviceId,
            record: record
        )
        if sourceState == .active, consent == .ask {
            onAskConsent?(context.deviceId)
            sendSinkState(context: context, force: .askPending)
        }
        return .handled
    }

    private func handleAppInfo(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard let info = AndroidNotificationMessages.decodeAppInfo(
            message.body
        ) else {
            sendError(
                ControlErrorCode.badMessage,
                ref: message,
                context: context,
                detail: "bad_message"
            )
            return .handled
        }
        apps[info.appId] = NotificationAppInfo(
            appId: info.appId,
            packageName: info.packageName,
            label: info.label,
            iconHash: info.iconHash
        )
        return .handled
    }

    // swiftlint:disable:next function_body_length
    private func handlePost(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard let post = AndroidNotificationMessages.decodePost(
            message.body
        ) else {
            sendError(
                ControlErrorCode.badMessage,
                ref: message,
                context: context,
                detail: "bad_message"
            )
            return .handled
        }
        guard let app = apps[post.appId] else {
            sendError(
                AndroidNotificationErrorCode.unknownApp,
                ref: message,
                context: context,
                detail: "unknown_app"
            )
            return .handled
        }
        let muted = preferences.mutedPackages(for: context.deviceId)
        if muted.contains(app.packageName) {
            return .handled
        }
        let hash = MacNotificationRequestBuilder.contentHash(
            title: post.title,
            text: post.text,
            flags: post.flags
        )
        if let existing = ledger.entry(
            deviceId: context.deviceId,
            notifId: post.notifId
        ) {
            // Identical content, or catch-up of an already-delivered id.
            if existing.contentHash == hash
                || post.flags.contains(.catchUp) {
                return .handled
            }
        }
        guard rateGuard.allow(deviceId: context.deviceId) else {
            return .handled
        }
        let preview = preferences.previewMode(for: context.deviceId)
        let request = MacNotificationRequestBuilder.build(
            notifId: post.notifId,
            flags: post.flags,
            title: post.title,
            text: post.text,
            app: app,
            deviceId: context.deviceId,
            deviceName: deviceName(context.deviceId),
            preview: preview
        )
        center.add(request)
        ledger.record(
            deviceId: context.deviceId,
            notifId: post.notifId,
            identifier: request.identifier,
            contentHash: hash,
            time: context.now
        )
        maybeRequestIcon(app: app, context: context)
        return .handled
    }

    private func handleRemove(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard let notifId = AndroidNotificationMessages.decodeNotifId(
            message.body
        ) else {
            sendError(
                ControlErrorCode.badMessage,
                ref: message,
                context: context,
                detail: "bad_message"
            )
            return .handled
        }
        if let identifier = ledger.remove(
            deviceId: context.deviceId,
            notifId: notifId
        ) {
            center.removeDelivered(ids: [identifier])
        }
        return .handled
    }

    private func handleSyncEnd(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        guard let ids = AndroidNotificationMessages.decodeSyncEnd(
            message.body
        ) else {
            sendError(
                ControlErrorCode.badMessage,
                ref: message,
                context: context,
                detail: "bad_message"
            )
            return .handled
        }
        let removed = ledger.removeMissing(
            deviceId: context.deviceId,
            keep: Set(ids)
        )
        if !removed.isEmpty {
            center.removeDelivered(ids: removed)
        }
        return .handled
    }

    private func handleIconData(
        _ message: ControlMessage,
        context: ControlHandlerContext
    ) -> ControlHandleOutcome {
        defer { context.closeStream(message.streamId) }
        guard let decoded = AndroidNotificationMessages.decodeIconData(
            message.body,
            maxIconBytes: Self.maxIconBytes
        ) else {
            sendError(
                AndroidNotificationErrorCode.iconInvalid,
                ref: message,
                context: context,
                detail: "icon_invalid"
            )
            return .handled
        }
        let result = NotificationIconValidator.validate(
            png: decoded.png,
            expectedHash: decoded.iconHash,
            maxIconBytes: Self.maxIconBytes
        )
        switch result {
        case .success(let png):
            knownIcons.insert(decoded.iconHash)
            pendingIcons.remove(decoded.iconHash)
            onIconValidated?(decoded.iconHash, png)
            context.consumed(
                streamId: message.streamId,
                bytes: UInt32(message.body.count)
            )
        case .failure:
            pendingIcons.remove(decoded.iconHash)
            sendError(
                AndroidNotificationErrorCode.iconInvalid,
                ref: message,
                context: context,
                detail: "icon_invalid"
            )
        }
        return .handled
    }

    // MARK: - Helpers

    private func maybeRequestIcon(
        app: NotificationAppInfo,
        context: ControlHandlerContext
    ) {
        let hash = app.iconHash
        guard hash.contains(where: { $0 != 0 }) else { return }
        guard !knownIcons.contains(hash),
              !pendingIcons.contains(hash)
        else { return }
        guard let body = AndroidNotificationMessages.encodeIconRequest(
            appId: app.appId,
            iconHash: hash
        ) else { return }
        pendingIcons.insert(hash)
        _ = context.send(ControlMessage(
            capabilityId: Self.capabilityId,
            messageType: AndroidNotificationMessageType.iconRequest,
            body: body
        ))
    }

    public func setConsentOn(
        deviceId: Data,
        epoch: TrustEpoch,
        context: ControlHandlerContext?
    ) {
        preferences.setConsent(.on, for: deviceId, epoch: epoch)
        wantCatchUp = false
        if center.authorizationStatus() == .notDetermined {
            center.requestAuthorization { _ in }
        }
        if let context {
            sendSinkState(context: context)
        }
    }

    public func setConsentOff(
        deviceId: Data,
        epoch: TrustEpoch,
        context: ControlHandlerContext?
    ) {
        preferences.setConsent(.off, for: deviceId, epoch: epoch)
        if let context {
            sendSinkState(context: context)
        }
    }

    private func sendSinkState(
        context: ControlHandlerContext,
        force: AndroidNotificationSinkState? = nil
    ) {
        let state = force ?? currentSinkState(deviceId: context.deviceId)
        var flags: UInt8 = 0
        if state == .on, wantCatchUp {
            flags |= 1
        }
        let body = AndroidNotificationMessages.encodeSinkState(
            state: state,
            flags: flags
        )
        _ = context.send(ControlMessage(
            capabilityId: Self.capabilityId,
            messageType: AndroidNotificationMessageType.sinkState,
            body: body
        ))
    }

    private func currentSinkState(
        deviceId: Data
    ) -> AndroidNotificationSinkState {
        if availability() == .unusable {
            return .unavailable
        }
        let record = trustRecord(deviceId)
        switch preferences.consent(for: deviceId, record: record) {
        case .off:
            return .off
        case .ask:
            return .askPending
        case .on:
            switch center.authorizationStatus() {
            case .denied:
                return .osDenied
            case .authorized, .provisional, .ephemeral:
                return .on
            case .notDetermined:
                return .askPending
            }
        }
    }

    private func sendError(
        _ code: UInt16,
        ref: ControlMessage,
        context: ControlHandlerContext,
        detail: String
    ) {
        _ = context.send(.error(
            code: code,
            refCapability: Self.capabilityId,
            refType: ref.messageType,
            streamId: ref.streamId,
            detail: detail
        ))
    }
}
// swiftlint:enable type_body_length
