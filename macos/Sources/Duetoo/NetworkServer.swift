// swiftlint:disable file_length type_body_length function_body_length cyclomatic_complexity
// Spec 012 queue-serialized server — length from session routing + Spec 011 lifecycle.
import Foundation
import Network
import DuetooCore
import DuetooCrypto

enum ReceiverDisconnectReason {
    case closed
    case timedOut
}

struct PairingPanelRequest: Equatable {
    var deviceId: Data
    var name: String
    var address: String
    var transport: DeviceTransport
    var deadlineNanos: UInt64
    var sessionKey: ObjectIdentifier
}

struct IncomingPromptRequest: Equatable {
    var deviceId: Data
    var name: String
    var address: String
    var transport: DeviceTransport
    var deadlineNanos: UInt64
    var queuedCount: Int
    var sessionKey: ObjectIdentifier
}

/// Owns sockets + HostSession state on a single serial queue (Spec 011/012).
class NetworkServer {
    private let port: UInt16
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var sessions: [ObjectIdentifier: HostSession] = [:]
    private var receiverIDs: [ObjectIdentifier: ReceiverID] = [:]
    private var pendingSendStarted: [ObjectIdentifier: UInt64] = [:]
    private let bulkArbiter = BulkArbiter()
    private let controlRegistry = ControlPolicyRegistry()
    private let clipboardConsent: ClipboardConsentStore
    private let clipboardHub: ClipboardHub
    private var clipboardPoller: ClipboardPoller?
    private let notificationPreferences: NotificationPreferences =
        UserDefaultsNotificationPreferences()
    private let notificationCenter: MacNotificationCenter
    private let userNotificationAdapter: UserNotificationCenterAdapter?
    private var notificationHandler: AndroidNotificationHandler?
    private var timedOutKeys: Set<ObjectIdentifier> = []
    private let moves = TouchCoalescer()
    private let injectQueue = DispatchQueue(label: "com.dutoo.touch")
    private let queue = DispatchQueue(label: "com.tabletdisplay.network")
    private let queueKey = DispatchSpecificKey<UInt8>()
    private var reverseKeeper: ADBReverseKeeper?
    private var watchdogTimer: DispatchSourceTimer?
    private let sendWatchdog: SendAckWatchdog
    private let monotonic: () -> UInt64

    private let crypto: PairingCryptoProvider & AeadCryptoProvider
    private let store: TrustedDeviceStore
    /// App-lifetime pairing / denylist / incoming policy (Rev 2 §8.1).
    private let policy: PairingPolicy
    let incomingPolicy: IncomingRequestPolicy
    let qrSessions: QrPairingSessionStore
    private let denylist: DeviceDenylist
    private let trustChanges: TrustChangeBroadcaster
    private let trustLifecycle: TrustLifecycle
    private let budget: ConnectionBudget
    private var identity: HostIdentity
    private(set) var keychainAvailable: Bool
    private var tickTimer: DispatchSourceTimer?
    let sharedKmCoordinator = SharedKmCoordinator()
    let webcamCoordinator = WebcamCoordinator()
    /// In-memory trusted list for menu/deviceRows — never hits Keychain on the 1 Hz path.
    private var trustedCache: [TrustRecord] = []
    /// Latest hardware telemetry received from each device via Device Hub (`0x0040`).
    private var deviceTelemetryCache: [Data: DeviceTelemetry] = [:]
    private var lastPingSentNanos: [ObjectIdentifier: UInt64] = [:]

    /// Touch events include the authenticated deviceId when known.
    var onTouchEvent: ((TouchEvent, Data?) -> Void)?
    /// Spec 028 — Pro Stylus events (`0x0034 PEN_STYLUS`) with authenticated deviceId.
    var onPenEvent: ((PenEvent, Data) -> Void)?
    var onPenRelease: ((Data) -> Void)?
    /// Includes authenticated deviceId when known (Spec 016 per-session codec).
    var onNegotiated: ((HelloMessage, HandshakeReply, Data?) -> Void)?
    var onReceiverDisconnected: ((ReceiverID, Data?, ReceiverDisconnectReason) -> Void)?
    /// Ready receiver with deviceId + HELLO for Spec 014 per-source binding.
    var onReceiverReady: ((ReceiverID, Data, HelloMessage) -> Void)?
    var onDeviceListChanged: (() -> Void)?
    var onPairingRequest: ((PairingPanelRequest) -> Void)?
    var onIncomingPrompt: ((IncomingPromptRequest) -> Void)?
    /// (trigger, startStreamingImmediately from live panel / session).
    var onAutoStart: ((AutoStartTrigger, Bool) -> Void)?
    var onReverseCastStarted: ((Data) -> Void)?
    var onSecurityNotice: ((String) -> Void)?
    var onReleaseMouse: (() -> Void)?
    var onForgetFailed: ((Data) -> Void)?
    /// Spec 014 ready-receiver cap exceeded.
    var onReadyReceiverCapExceeded: ((Data) -> Void)?
    /// Spec 015 — sealed frame oversize; ask encoder for an IDR.
    /// Device that needs an IDR (nil when unknown); host routes by binding.
    var onRequestKeyframe: ((Data?) -> Void)?
    /// Current Extend count from AppDelegate binder (for menu disable).
    var extendCapReachedProvider: (() -> Bool)?
    /// Device Hub (`0x0040`) live hardware telemetry update (delivered on main).
    var onDeviceTelemetryChanged: ((Data, DeviceTelemetry) -> Void)?
    /// Device Hub (`0x0040`) feature launch status reply (delivered on main).
    var onFeatureStartStatus: ((Data, FeatureStartStatus) -> Void)?

    init(
        port: UInt16,
        sendWatchdog: SendAckWatchdog = SendAckWatchdog(),
        monotonic: @escaping () -> UInt64 = {
            DispatchTime.now().uptimeNanoseconds
        },
        crypto: PairingCryptoProvider & AeadCryptoProvider = CryptoKitPairingProvider(),
        store: TrustedDeviceStore? = nil,
        policy: PairingPolicy = PairingPolicy(),
        incomingPolicy: IncomingRequestPolicy = IncomingRequestPolicy(),
        denylist: DeviceDenylist = DeviceDenylist(),
        trustChanges: TrustChangeBroadcaster = TrustChangeBroadcaster(),
        hostName: String = HostSupport.computerName()
    ) {
        self.port = port
        self.sendWatchdog = sendWatchdog
        self.monotonic = monotonic
        self.crypto = crypto
        let keychainStore = store ?? KeychainTrustedDeviceStore()
        self.store = keychainStore
        self.policy = policy
        self.incomingPolicy = incomingPolicy
        self.qrSessions = QrPairingSessionStore(crypto: crypto)
        self.denylist = denylist
        self.trustChanges = trustChanges
        self.trustLifecycle = TrustLifecycle(
            store: keychainStore,
            denylist: denylist,
            broadcaster: trustChanges
        )
        self.budget = ConnectionBudget()
        let loaded = HostIdentityStore.loadOrCreate(crypto: crypto, hostName: hostName)
        self.identity = loaded.0
        self.keychainAvailable = loaded.keychainAvailable && keychainStore.isAvailable
        let consent = UserDefaultsClipboardConsentStore()
        self.clipboardConsent = consent
        self.clipboardHub = ClipboardHub(
            pasteboard: SystemPasteboard(),
            consent: consent
        )
        if NotificationAvailability.isUsable() {
            let adapter = UserNotificationCenterAdapter()
            self.userNotificationAdapter = adapter
            self.notificationCenter = adapter
        } else {
            self.userNotificationAdapter = nil
            self.notificationCenter = NullMacNotificationCenter()
        }
        queue.setSpecific(key: queueKey, value: 1)
        ClipboardHandler.registerPolicy(in: controlRegistry) { [store = keychainStore] deviceId in
            (try? store.get(deviceId: deviceId)) != nil
        }
        let handler = AndroidNotificationHandler(
            preferences: notificationPreferences,
            center: notificationCenter,
            rateGuard: MacNotificationRateGuard(
                now: { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }
            ),
            deviceName: { [weak self] id in
                self?.trustedCache.first { $0.deviceId == id }?.name
                    ?? "Device"
            },
            trustRecord: { [weak self] id in
                self?.trustedCache.first { $0.deviceId == id }
            },
            availability: { NotificationAvailability.status() },
            onIconValidated: { [weak self] hash, png in
                self?.userNotificationAdapter?.cacheIcon(hash: hash, png: png)
            }
        )
        self.notificationHandler = handler
        AndroidNotificationHandler.registerPolicy(
            in: controlRegistry,
            preferences: notificationPreferences,
            trustRecord: { [weak self] id in
                self?.trustedCache.first { $0.deviceId == id }
            },
            osUsable: {
                NotificationAvailability.isUsable()
                    && handler.center.authorizationStatus() != .denied
            }
        )
        trustChanges.register(
            NotificationForgetObserver(
                preferences: notificationPreferences,
                onForgotten: { [weak self] deviceId in
                    guard let self else { return }
                    let prefix = "duetoo.android."
                        + deviceId.map { String(format: "%02x", $0) }.joined()
                        + "."
                    let ids = self.notificationCenter.deliveredIds()
                        .filter { $0.hasPrefix(prefix) }
                    if !ids.isEmpty {
                        self.notificationCenter.removeDelivered(ids: ids)
                    }
                }
            ),
            name: "notifications"
        )
        let fileSettings = FileTransferSettings(
            store: UserDefaultsFileTransferSettingsStore()
        ) { [weak self] deviceId in
            try? self?.store.get(deviceId: deviceId)
        }
        self.fileTransferSettings = fileSettings
        FileTransferPolicy.register(in: controlRegistry, settings: fileSettings)
        #if DEBUG
        DebugSinkHandler.registerPolicy(in: controlRegistry)
        #endif
        self.clipboardPoller = ClipboardPoller(hub: clipboardHub) { [weak self] events in
            self?.dispatchClipboardEvents(events)
        }
    }

    private var fileTransferSettings: FileTransferSettings!
    private let fileConsentPrompter = PendingConsentPrompter()
    private lazy var fileJournalStore: JournalStore = {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
            .appendingPathComponent("Duetoo", isDirectory: true)
            .appendingPathComponent("file-transfer", isDirectory: true)
        return FileJournalFileStore(directory: support)
    }()
    /// AppDelegate wires the Accept/Decline panel here.
    var onFileOfferPrompt: (
        (
            _ deviceLabel: String,
            _ names: [String],
            _ count: Int,
            _ total: UInt64,
            _ risky: Bool,
            _ respond: @escaping (ConsentDecision) -> Void
        ) -> Void
    )? {
        didSet { wireFileConsentPrompter() }
    }

    private lazy var reverseCastConsentStore: CastConsentStore =
        CastConsentKeychainStore()
    private lazy var reverseCastCoordinator = ReverseCastCoordinator()

    private func makeControlHandlers() -> [ControlCapabilityHandler] {
        let downloads = FileManager.default.urls(
            for: .downloadsDirectory,
            in: .userDomainMask
        ).first!
            .appendingPathComponent("Duetoo", isDirectory: true)
        let fileHandler = FileTransferHandler(
            settings: fileTransferSettings,
            sinkFactory: { PosixFileSink(folder: downloads) },
            hasherFactory: CryptoKitHasherFactory(),
            freeSpace: VolumeFreeSpaceProbe(url: downloads),
            prompter: fileConsentPrompter,
            journal: fileJournalStore,
            videoHealth: LinkHealthVideoSource()
        )
        ReverseCastHandler.registerPolicy(in: controlRegistry)
        ReverseCastInputHandler.registerPolicy(in: controlRegistry)
        SharedKmHandler.registerPolicy(in: controlRegistry)
        WebcamHandler.registerPolicy(in: controlRegistry)
        PenStylusHandler.registerPolicy(in: controlRegistry)
        DeviceHubHandler.registerPolicy(in: controlRegistry)
        wireSharedKmCoordinator()
        wireWebcamCoordinator()
        reverseCastCoordinator.onPointerEvent = { [weak self] deviceId, event in
            self?.sendReverseCastInput(deviceId: deviceId) { handler, dispatcher in
                handler.sendPointer(event, context: dispatcher)
            }
        }
        reverseCastCoordinator.onKeyEvent = { [weak self] deviceId, event in
            self?.sendReverseCastInput(deviceId: deviceId) { handler, dispatcher in
                handler.sendKey(event, context: dispatcher)
            }
        }
        reverseCastCoordinator.onNavAction = { [weak self] deviceId, action in
            self?.sendReverseCastInput(deviceId: deviceId) { handler, dispatcher in
                handler.sendNav(action, context: dispatcher)
            }
        }
        reverseCastCoordinator.onDropFiles = { [weak self] deviceId, urls in
            self?.offerFileURLsFromCastDrop(urls, toDeviceId: deviceId)
        }
        reverseCastCoordinator.transferSnapshotsProvider = { [weak self] deviceId in
            self?.transferSnapshots(forDeviceId: deviceId) ?? []
        }
        reverseCastCoordinator.onCastWindowOpened = { [weak self] deviceId in
            self?.onReverseCastStarted?(deviceId)
        }
        reverseCastCoordinator.physicalScreenSizeProvider = { [weak self] deviceId in
            guard let self else { return nil }
            if let telemetry = self.deviceTelemetry(for: deviceId),
               telemetry.screenWidthPx > 0, telemetry.screenHeightPx > 0 {
                return (telemetry.screenWidthPx, telemetry.screenHeightPx)
            }
            if let hello = self.hello(for: deviceId),
               hello.widthPx > 0, hello.heightPx > 0 {
                return (Int(hello.widthPx), Int(hello.heightPx))
            }
            return nil
        }
        let hevcBit: UInt8 = HostHevcSupport.isAvailable
            ? ReverseCastCapability.codecHevc : 0
        let hostParams = ReverseCastCapability.HostParams(
            decodeCodecMask: ReverseCastCapability.codecAvc | hevcBit,
            maxPixels: UInt32(CastQualityPlan.absolutePixelCap)
        )
        let reverse = ReverseCastHandler(
            consentStore: reverseCastConsentStore,
            hostParams: hostParams,
            trustEpoch: { TrustEpoch(rawValue: 0) },
            onEffects: { [weak self] deviceId, effects in
                guard let self else { return }
                let label = self.trustedCache.first { $0.deviceId == deviceId }?.name
                    ?? "Device"
                self.reverseCastCoordinator.setDeviceName(label, for: deviceId)
                self.reverseCastCoordinator.handleEffects(
                    deviceId: deviceId,
                    effects: effects,
                    acceptUser: { [weak self] always in
                        self?.respondReverseCastConsent(
                            deviceId: deviceId,
                            accepted: true,
                            remember: always
                        )
                    },
                    declineUser: { [weak self] in
                        self?.respondReverseCastConsent(
                            deviceId: deviceId,
                            accepted: false,
                            remember: false
                        )
                    }
                )
            }
        )
        let reverseInput = ReverseCastInputHandler { [weak self] deviceId, state in
            self?.reverseCastCoordinator.updateControlState(state, for: deviceId)
        }
        let sharedKm = SharedKmHandler(
            onStateChanged: { [weak self] deviceId, state in
                self?.sharedKmCoordinator.updateRemoteState(state, for: deviceId)
            },
            onRemoteLeave: { [weak self] deviceId, _ in
                self?.sharedKmCoordinator.handleRemoteLeave(for: deviceId)
            }
        )
        let webcam = WebcamHandler { [weak self] deviceId, effects in
            guard let self else { return }
            let label = self.trustedCache.first { $0.deviceId == deviceId }?.name ?? "Device"
            self.webcamCoordinator.setDeviceName(label, for: deviceId)
            self.webcamCoordinator.handleEffects(deviceId: deviceId, effects: effects)
        }
        let deviceHub = DeviceHubHandler(
            onTelemetry: { [weak self] deviceId, telemetry in
                guard let self else { return }
                self.deviceTelemetryCache[deviceId] = telemetry
                DispatchQueue.main.async { [weak self] in
                    self?.onDeviceTelemetryChanged?(deviceId, telemetry)
                }
            },
            onFeatureStatus: { [weak self] deviceId, status in
                DispatchQueue.main.async { [weak self] in
                    self?.onFeatureStartStatus?(deviceId, status)
                }
            }
        )
        let penStylus = PenStylusHandler(
            onPenEvent: { [weak self] deviceId, event in
                self?.onPenEvent?(event, deviceId)
            },
            onRelease: { [weak self] deviceId in
                self?.onPenRelease?(deviceId)
            }
        )
        var handlers: [ControlCapabilityHandler] = [
            ClipboardHandler(
                hub: clipboardHub,
                trustRecord: { [store] deviceId in
                    try? store.get(deviceId: deviceId)
                }
            ),
            fileHandler,
            reverse,
            reverseInput,
            sharedKm,
            webcam,
            penStylus,
            deviceHub
        ]
        if let notificationHandler {
            handlers.append(notificationHandler)
        }
        #if DEBUG
        handlers.append(DebugSinkHandler())
        #endif
        return handlers
    }

    func setNotificationsEnabled(_ enabled: Bool, deviceId: Data) {
        queue.async { [weak self] in
            guard let self,
                  let handler = self.notificationHandler,
                  let record = self.trustedCache.first(
                    where: { $0.deviceId == deviceId }
                  )
            else { return }
            if enabled {
                if handler.center.authorizationStatus() == .denied {
                    HostSupport.showNotificationsPermissionAlert()
                }
                handler.setConsentOn(
                    deviceId: deviceId,
                    epoch: record.epoch,
                    context: nil
                )
            } else {
                handler.setConsentOff(
                    deviceId: deviceId,
                    epoch: record.epoch,
                    context: nil
                )
            }
        }
    }

    private func respondReverseCastConsent(
        deviceId: Data,
        accepted: Bool,
        remember: Bool
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            for (key, session) in self.sessions where session.deviceId == deviceId {
                guard let dispatcher = session.controlDispatcher,
                      let reverse = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.reverseCast
                      ) as? ReverseCastHandler,
                      let connection = self.connections[key]
                else { continue }
                if accepted {
                    reverse.userAccepted(
                        deviceId: deviceId,
                        remember: remember,
                        context: dispatcher
                    )
                } else {
                    reverse.userDeclined(deviceId: deviceId, context: dispatcher)
                }
                let out = session.flushControl()
                self.applyOutput(out, key: key, connection: connection)
            }
        }
    }

    private func wireSharedKmCoordinator() {
        sharedKmCoordinator.onSendEnter = { [weak self] deviceId, enter in
            self?.sendSharedKm(deviceId: deviceId) { $0.sendEnter(enter, context: $1) }
        }
        sharedKmCoordinator.onSendLeave = { [weak self] deviceId, leave in
            self?.sendSharedKm(deviceId: deviceId) { $0.sendLeave(leave, context: $1) }
        }
        sharedKmCoordinator.onSendPointer = { [weak self] deviceId, event in
            self?.sendSharedKm(deviceId: deviceId) { $0.sendPointer(event, context: $1) }
        }
        sharedKmCoordinator.onSendKey = { [weak self] deviceId, event in
            self?.sendSharedKm(deviceId: deviceId) { $0.sendKey(event, context: $1) }
        }
        sharedKmCoordinator.onSendNav = { [weak self] deviceId, action in
            self?.sendSharedKm(deviceId: deviceId) { $0.sendNav(action, context: $1) }
        }
    }

    private func sendSharedKm(
        deviceId: Data,
        action: @escaping (SharedKmHandler, ControlDispatcher) -> Bool
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            for (key, session) in self.sessions where session.deviceId == deviceId {
                guard let dispatcher = session.controlDispatcher,
                      let kmHandler = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.sharedKm
                      ) as? SharedKmHandler,
                      let connection = self.connections[key]
                else { continue }
                if action(kmHandler, dispatcher) {
                    let out = session.flushControl()
                    self.applyOutput(out, key: key, connection: connection)
                }
            }
        }
    }

    private func wireWebcamCoordinator() {
        webcamCoordinator.onSendConfig = { [weak self] deviceId, config in
            self?.sendWebcam(deviceId: deviceId) { $0.sendConfig(config, context: $1) }
        }
        webcamCoordinator.onSendStop = { [weak self] deviceId, reason in
            self?.sendWebcam(deviceId: deviceId) { $0.sendStop(reason, context: $1) }
        }
    }

    func requestWebcam(deviceId: Data, request: WebcamRequest = WebcamRequest()) {
        sendWebcam(deviceId: deviceId) { $0.sendRequest(request, context: $1) }
    }

    private func sendWebcam(
        deviceId: Data,
        action: @escaping (WebcamHandler, ControlDispatcher) -> Bool
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            for (key, session) in self.sessions where session.deviceId == deviceId {
                guard let dispatcher = session.controlDispatcher,
                      let webcamHandler = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.webcamMic
                      ) as? WebcamHandler,
                      let connection = self.connections[key]
                else { continue }
                if action(webcamHandler, dispatcher) {
                    let out = session.flushControl()
                    self.applyOutput(out, key: key, connection: connection)
                }
            }
        }
    }

    private func sendReverseCastInput(
        deviceId: Data,
        action: @escaping (ReverseCastInputHandler, ControlDispatcher) -> Bool
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            for (key, session) in self.sessions where session.deviceId == deviceId {
                guard let dispatcher = session.controlDispatcher,
                      let inputHandler = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.reverseCastInput
                      ) as? ReverseCastInputHandler,
                      let connection = self.connections[key]
                else { continue }
                if action(inputHandler, dispatcher) {
                    let out = session.flushControl()
                    self.applyOutput(out, key: key, connection: connection)
                }
            }
        }
    }

    func setNotificationPreview(
        _ mode: NotificationPreviewMode,
        deviceId: Data
    ) {
        queue.async { [weak self] in
            self?.notificationPreferences.setPreviewMode(
                mode,
                for: deviceId
            )
        }
    }

    // MARK: - Device Hub (0x0040)

    func deviceTelemetry(for deviceId: Data) -> DeviceTelemetry? {
        var result: DeviceTelemetry?
        onQueue { result = self.deviceTelemetryCache[deviceId] }
        return result
    }

    func latencyMs(for deviceId: Data) -> Int? {
        var result: Int?
        onQueue {
            for session in self.sessions.values where session.deviceId == deviceId {
                if let rtt = session.controlDispatcher?.lastRttMs {
                    result = rtt
                    break
                }
            }
        }
        return result
    }

    func isDeviceHubNegotiated(for deviceId: Data) -> Bool {
        var negotiated = false
        onQueue {
            for session in self.sessions.values where session.deviceId == deviceId {
                if let handler = session.controlDispatcher?.capabilityHandler(
                    id: ControlCapabilityId.deviceHub
                ) as? DeviceHubHandler, handler.negotiated {
                    negotiated = true
                    break
                }
            }
        }
        return negotiated
    }

    @MainActor
    func isReverseCasting(deviceId: Data) -> Bool {
        reverseCastCoordinator.isCasting(deviceId: deviceId)
    }

    @MainActor
    func reverseCastWindowNumber(for deviceId: Data) -> Int? {
        reverseCastCoordinator.windowNumber(for: deviceId)
    }

    @MainActor
    func stopReverseCast(for deviceId: Data) {
        reverseCastCoordinator.stopCast(for: deviceId)
    }

    /// Sends `FEATURE_START_REQUEST` over the Device Hub capability (`0x0040`).
    /// Returns the allocated `requestId` if sent, or `nil` if the device is not connected
    /// or does not support `0x0040`.
    func requestFeatureStart(
        _ feature: DeviceHubFeature,
        deviceId: Data
    ) -> UInt32? {
        var requestId: UInt32?
        onQueue {
            for (key, session) in self.sessions where session.deviceId == deviceId {
                guard let dispatcher = session.controlDispatcher,
                      let hub = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.deviceHub
                      ) as? DeviceHubHandler,
                      let connection = self.connections[key]
                else { continue }
                if feature == .reverseCast,
                   let reverse = dispatcher.capabilityHandler(
                    id: ControlCapabilityId.reverseCast
                   ) as? ReverseCastHandler {
                    reverse.preauthorizeMacInitiatedRequest(
                        deviceId: deviceId,
                        nowMs: dispatcher.now
                    )
                }
                if let id = hub.requestFeatureStart(feature, context: dispatcher) {
                    requestId = id
                    let out = session.flushControl()
                    self.applyOutput(out, key: key, connection: connection)
                    break
                }
            }
        }
        return requestId
    }

    func setClipboardMode(deviceId: Data, mode: ClipboardMode) {
        onQueue {
            let record = try? self.store.get(deviceId: deviceId)
            let epoch = record?.epoch ?? TrustEpoch(rawValue: 0)
            let events = self.clipboardHub.setMode(mode, deviceId: deviceId, epoch: epoch)
            self.dispatchClipboardEvents(events)
            self.clipboardPoller?.sync()
            // Must hop to main — sync notify → updateMenu → readyClientHellos
            // re-enters this queue and traps (Wave 2 Spec 022 menu crash).
            self.notifyDeviceList()
        }
    }

    func setClipboardPaused(_ paused: Bool) {
        onQueue {
            _ = self.clipboardHub.setPaused(paused)
            self.clipboardPoller?.sync()
            self.notifyDeviceList()
        }
    }

    func clipboardMode(for deviceId: Data) -> ClipboardMode {
        var mode: ClipboardMode = .off
        onQueue {
            if let attached = self.clipboardHub.devices[deviceId] {
                mode = attached.mode
            } else if let record = try? self.store.get(deviceId: deviceId) {
                mode = self.clipboardConsent.mode(
                    for: deviceId,
                    record: record
                )
            }
        }
        return mode
    }

    func isClipboardPaused() -> Bool {
        var paused = false
        onQueue { paused = self.clipboardHub.paused }
        return paused
    }

    func isNotificationsEnabled(for deviceId: Data) -> Bool {
        var enabled = false
        onQueue {
            let record = try? self.store.get(deviceId: deviceId)
            enabled = self.notificationPreferences.consent(
                for: deviceId,
                record: record
            ) == .on
        }
        return enabled
    }

    func notificationPreviewMode(for deviceId: Data) -> NotificationPreviewMode {
        var mode: NotificationPreviewMode = .always
        onQueue {
            mode = self.notificationPreferences.previewMode(for: deviceId)
        }
        return mode
    }

    private func dispatchClipboardEvents(_ events: [ClipboardHubEvent]) {
        for event in events {
            guard case .command(let deviceId, let command) = event else { continue }
            guard case .sendText(let clipId, let flags, let text) = command else { continue }
            for (key, session) in self.sessions {
                guard session.deviceId == deviceId,
                      let connection = self.connections[key]
                else { continue }
                let streamNeeded = ClipboardMessages.requiresStream(
                    textByteCount: text.count
                )
                // Prefer dispatcher send when channel is ready.
                if let dispatcher = session.controlDispatcher {
                    let streamId: UInt32 = streamNeeded ? dispatcher.requestStream() : 0
                    let message = ClipboardMessages.controlText(
                        clipId: clipId,
                        flags: flags,
                        text: text,
                        streamId: streamId
                    )
                    _ = dispatcher.send(message)
                    if streamId != 0 { dispatcher.closeStream(streamId) }
                }
                _ = connection
            }
        }
    }

    deinit { stop() }

    func start() { onQueue { self.startOnQueue() } }
    func stop() { onQueue { self.stopOnQueue() } }

    func disconnectAllClients() {
        onQueue {
            for (key, connection) in Array(self.connections) {
                if let session = self.sessions[key] {
                    let out = session.disconnect(reason: .macQuitting)
                    self.applyOutput(out, key: key, connection: connection)
                }
                connection.cancel()
            }
        }
    }

    func broadcast(videoData: Data) {
        queue.async { [weak self] in
            self?.broadcastOnQueue(videoData, onlyDeviceIds: nil)
        }
    }

    /// Spec 014 — send VIDF only to the listed deviceIds (Mirror fan-out / Extend unicast).
    func send(videoData: Data, toDeviceIds deviceIds: [Data]) {
        let set = Set(deviceIds)
        queue.async { [weak self] in
            self?.broadcastOnQueue(videoData, onlyDeviceIds: set)
        }
    }

    func openPairingWindow() {
        onQueue {
            // FR-079: Pair New Device… un-pauses incoming requests.
            self.incomingPolicy.setPaused(false)
            self.policy.openWindow(now: self.monotonic())
            self.notifyDeviceList()
        }
    }

    func setIncomingPaused(_ paused: Bool) {
        onQueue {
            self.incomingPolicy.setPaused(paused)
            self.notifyDeviceList()
        }
    }

    var isIncomingPaused: Bool {
        var value = false
        onQueue { value = self.incomingPolicy.isPaused }
        return value
    }

    struct CreatedQrSession {
        var qid: Data
        var token: Data
        var uri: String
    }

    @discardableResult
    func createQrSession() -> CreatedQrSession? {
        var result: CreatedQrSession?
        onQueue {
            let now = self.monotonic()
            let session = self.qrSessions.create(now: now)
            let fp = PairingCrypto.hostFingerprint(
                crypto: self.crypto,
                hostPub: self.identity.publicKey
            )
            let ip = HostSupport.localIPAddress() ?? "127.0.0.1"
            let uri = QrPairingPayload.buildURI(
                address: ip,
                hostId: self.identity.hostId,
                fingerprint: fp,
                qid: session.qid,
                token: session.qrToken
            )
            result = CreatedQrSession(
                qid: session.qid,
                token: session.qrToken,
                uri: uri
            )
        }
        return result
    }

    /// HELLO sizes for sessions that can already receive video (multi-client plan).
    func readyClientHellos() -> [HelloMessage] {
        ReentrantDispatch.sync(on: queue, key: queueKey) {
            sessions.values.compactMap { session in
                session.canReceiveVideo ? session.hello : nil
            }
        }
    }

    func invalidateQrSession() {
        onQueue { self.qrSessions.invalidate() }
    }

    /// App/panel-owned snapshot of QR / pairing toggles (FR-088).
    private var qrPanelOptions = QrPanelOptions.default

    func setQrPanelOptions(_ options: QrPanelOptions) {
        onQueue {
            self.qrPanelOptions = options
            self.applyQrPanelOptionsToSessions()
        }
    }

    var currentQrPanelOptions: QrPanelOptions {
        var value = QrPanelOptions.default
        onQueue { value = self.qrPanelOptions }
        return value
    }

    func setQrApprovalOptions(
        sessionKey: ObjectIdentifier,
        permission: DevicePermission,
        remember: Bool,
        startStreamingImmediately: Bool
    ) {
        onQueue {
            self.qrPanelOptions = QrPanelOptions(
                permission: permission,
                remember: remember,
                startStreamingImmediately: startStreamingImmediately
            )
            if let session = self.sessions[sessionKey] {
                self.apply(options: self.qrPanelOptions, to: session)
            } else {
                self.applyQrPanelOptionsToSessions()
            }
        }
    }

    private func applyQrPanelOptionsToSessions() {
        for session in sessions.values {
            apply(options: qrPanelOptions, to: session)
        }
    }

    private func apply(options: QrPanelOptions, to session: HostSession) {
        session.qrApprovalPermission = options.permission
        session.qrApprovalRemember = options.remember
        session.startStreamingImmediately = options.startStreamingImmediately
    }

    func closePairingWindow() {
        onQueue {
            self.policy.closeWindow()
            self.notifyDeviceList()
        }
    }

    func pairingWindowRemainingSeconds() -> UInt64 {
        var remaining: UInt64 = 0
        onQueue {
            remaining = self.policy.windowSnapshot(now: self.monotonic()).remainingSeconds
        }
        return remaining
    }

    func submitPairingCode(
        sessionKey: ObjectIdentifier,
        code: String,
        permission: DevicePermission,
        remember: Bool
    ) -> PairingCodeResult {
        var result: PairingCodeResult = .notPending
        onQueue {
            guard let session = self.sessions[sessionKey],
                  let connection = self.connections[sessionKey] else {
                result = .notPending
                return
            }
            let outcome = session.submitCode(
                code,
                permission: permission,
                remember: remember && self.keychainAvailable,
                now: self.monotonic()
            )
            result = outcome.result
            self.applyOutput(
                outcome.output,
                key: sessionKey,
                connection: connection
            )
            self.notifyDeviceList()
        }
        return result
    }

    func rejectPairing(sessionKey: ObjectIdentifier) {
        onQueue {
            guard let session = self.sessions[sessionKey],
                  let connection = self.connections[sessionKey] else { return }
            let out = session.reject(now: self.monotonic())
            self.applyOutput(out, key: sessionKey, connection: connection)
            self.notifyDeviceList()
        }
    }

    func acceptIncoming(sessionKey: ObjectIdentifier) {
        onQueue {
            guard let session = self.sessions[sessionKey],
                  let connection = self.connections[sessionKey] else { return }
            let out = session.acceptIncoming(now: self.monotonic())
            self.applyOutput(out, key: sessionKey, connection: connection)
            self.emitPromotedIncomingPromptIfNeeded()
            self.notifyDeviceList()
        }
    }

    func declineIncoming(sessionKey: ObjectIdentifier) {
        onQueue {
            guard let session = self.sessions[sessionKey],
                  let connection = self.connections[sessionKey] else { return }
            let out = session.declineIncoming(now: self.monotonic())
            self.applyOutput(out, key: sessionKey, connection: connection)
            self.emitPromotedIncomingPromptIfNeeded()
            self.notifyDeviceList()
        }
    }

    /// Session key of the incoming prompt last pushed to the UI.
    private var lastEmittedIncomingPromptKey: ObjectIdentifier?

    /// After Accept/Decline/timeout, show the next queued prompt (FR-078).
    private func emitPromotedIncomingPromptIfNeeded() {
        guard let next = incomingPolicy.visiblePrompt,
              let session = sessions[next.sessionToken] else {
            lastEmittedIncomingPromptKey = nil
            return
        }
        // Do not re-emit the same visible prompt (Accept on wrong session, etc.).
        if lastEmittedIncomingPromptKey == next.sessionToken { return }
        lastEmittedIncomingPromptKey = next.sessionToken
        session.noteIncomingPromptVisible(deadlineNanos: next.deadlineNanos)
        let request = IncomingPromptRequest(
            deviceId: next.deviceId,
            name: next.name,
            address: next.address,
            transport: next.transport,
            deadlineNanos: next.deadlineNanos,
            queuedCount: next.queuedCount,
            sessionKey: next.sessionToken
        )
        let callback = onIncomingPrompt
        DispatchQueue.main.async { callback?(request) }
    }

    /// Rebuild a pairing panel request for a pending device (Enter Code menu).
    func pendingPairingRequest(deviceId: Data) -> PairingPanelRequest? {
        var request: PairingPanelRequest?
        onQueue {
            for (key, session) in self.sessions {
                guard session.deviceId == deviceId, session.isPendingApproval else {
                    continue
                }
                request = PairingPanelRequest(
                    deviceId: deviceId,
                    name: session.deviceName,
                    address: session.remoteAddress,
                    transport: session.transport,
                    deadlineNanos: session.pendingDeadlineNanos ?? self.monotonic(),
                    sessionKey: key
                )
                break
            }
        }
        return request
    }

    func rejectPairing(deviceId: Data) {
        onQueue {
            for (key, session) in self.sessions
            where session.deviceId == deviceId && session.isPendingApproval {
                guard let connection = self.connections[key] else { continue }
                let out = session.reject(now: self.monotonic())
                self.applyOutput(out, key: key, connection: connection)
            }
            self.notifyDeviceList()
        }
    }

    func setPermission(deviceId: Data, permission: DevicePermission) {
        onQueue {
            var livePermission: DevicePermission?
            for (key, session) in self.sessions where session.deviceId == deviceId {
                if session.state == .streaming {
                    livePermission = livePermission ?? session.permission
                }
                if let connection = self.connections[key] {
                    let out = session.setPermission(permission)
                    self.applyOutput(out, key: key, connection: connection)
                }
            }
            self.trustLifecycle.setPermission(
                deviceId: deviceId,
                to: permission,
                livePermission: livePermission
            )
            self.refreshTrustedCache()
            self.notifyDeviceList()
        }
    }

    /// Spec 021 — per-device Files On/Off (own consent store).
    func setFilesEnabled(_ enabled: Bool, deviceId: Data) {
        onQueue {
            guard let record = try? self.store.get(deviceId: deviceId)
                ?? self.trustedCache.first(where: { $0.deviceId == deviceId })
            else { return }
            self.fileTransferSettings.setEnabled(
                enabled,
                deviceId: deviceId,
                epoch: record.epoch
            )
            for session in self.sessions.values where session.deviceId == deviceId {
                session.controlDispatcher?.reevaluatePolicy(
                    capabilityId: ControlCapabilityId.fileTransfer
                )
            }
            self.notifyDeviceList()
        }
    }

    func isFilesEnabled(deviceId: Data) -> Bool {
        var enabled = true
        onQueue { enabled = self.fileTransferSettings.isEnabled(deviceId: deviceId) }
        return enabled
    }

    /// Drop-panel targets for connected ready sessions.
    func fileDropDeviceInputs() -> [FileDropDeviceInput] {
        var inputs: [FileDropDeviceInput] = []
        onQueue {
            for session in self.sessions.values {
                guard let deviceId = session.deviceId,
                      session.isReady,
                      !session.isPendingApproval
                else { continue }
                let hasCapability = self.fileTransferNegotiated(on: session)
                inputs.append(
                    FileDropDeviceInput(
                        id: deviceId,
                        name: session.deviceName,
                        hasCapability: hasCapability,
                        filesEnabled: self.fileTransferSettings.isEnabled(
                            deviceId: deviceId
                        )
                    )
                )
            }
        }
        return inputs
    }

    func transferSnapshots() -> [TransferSnapshot] {
        var snaps: [TransferSnapshot] = []
        onQueue {
            for session in self.sessions.values {
                guard let dispatcher = session.controlDispatcher,
                      let handler = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.fileTransfer
                      ) as? FileTransferHandler
                else { continue }
                snaps.append(contentsOf: handler.transferSnapshots())
            }
        }
        return snaps
    }

    func transferSnapshots(forDeviceId deviceId: Data) -> [TransferSnapshot] {
        var snaps: [TransferSnapshot] = []
        onQueue {
            for session in self.sessions.values where session.deviceId == deviceId {
                guard let dispatcher = session.controlDispatcher,
                      let handler = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.fileTransfer
                      ) as? FileTransferHandler
                else { continue }
                snaps.append(contentsOf: handler.transferSnapshots())
            }
        }
        return snaps
    }

    func offerFileURLsFromCastDrop(_ urls: [URL], toDeviceId deviceId: Data) -> String? {
        var error: String?
        onQueue {
            guard let session = self.sessions.values.first(
                where: { $0.deviceId == deviceId && $0.isReady && !$0.isPendingApproval }
            ) else {
                error = "Device disconnected"
                let shortId = deviceId.prefix(4).map { String(format: "%02x", $0) }.joined()
                DuetooLog.log("FileDrop cast drop rejected: device disconnected (\(shortId))")
                return
            }
            guard self.fileTransferNegotiated(on: session) else {
                error = "File Drop unavailable on this device"
                DuetooLog.log("FileDrop cast drop rejected: capability not negotiated for \(session.deviceName)")
                return
            }
            guard self.fileTransferSettings.isEnabled(deviceId: deviceId) else {
                error = "File Drop is disabled for this device"
                DuetooLog.log("FileDrop cast drop rejected: disabled for \(session.deviceName)")
                return
            }
            DuetooLog.log("FileDrop cast drop offering \(urls.count) file(s) to \(session.deviceName)")
            self.offerFilesOnQueue(urls, session: session)
        }
        return error
    }

    /// Offer local file URLs to one device, or every capable device when `deviceId` is empty.
    func offerFileURLs(_ urls: [URL], toDeviceId deviceId: Data) {
        onQueue {
            let targets: [HostSession]
            if deviceId.isEmpty {
                targets = self.sessions.values.filter {
                    $0.isReady
                        && !$0.isPendingApproval
                        && self.fileTransferNegotiated(on: $0)
                        && ($0.deviceId.map {
                            self.fileTransferSettings.isEnabled(deviceId: $0)
                        } ?? false)
                }
            } else {
                targets = self.sessions.values.filter {
                    $0.deviceId == deviceId && $0.isReady
                }
            }
            for session in targets {
                self.offerFilesOnQueue(urls, session: session)
            }
        }
    }

    func cancelFileTransfers(forDeviceId deviceId: Data?) {
        onQueue {
            for (key, session) in self.sessions {
                if let deviceId, session.deviceId != deviceId { continue }
                guard let dispatcher = session.controlDispatcher,
                      let handler = dispatcher.capabilityHandler(
                        id: ControlCapabilityId.fileTransfer
                      ) as? FileTransferHandler
                else { continue }
                handler.cancelActive(context: dispatcher)
                if let connection = self.connections[key] {
                    let out = session.pumpFileTransfer()
                    self.applyOutput(out, key: key, connection: connection)
                }
            }
        }
    }

    /// Drop-panel rows for connected sessions that may receive files.
    func fileDropTargets() -> [FileDropTargetRow] {
        FileDropTargetsPresenter.rows(devices: fileDropDeviceInputs())
    }

    func setDisplayMode(deviceId: Data, mode: DisplayMode) {
        onQueue {
            var touchedLive = false
            for (key, session) in self.sessions where session.deviceId == deviceId {
                if let connection = self.connections[key] {
                    let out = session.setDisplayMode(mode)
                    self.applyOutput(out, key: key, connection: connection)
                }
                touchedLive = true
            }
            if !touchedLive {
                try? self.store.updateDisplayMode(deviceId: deviceId, displayMode: mode)
            }
            self.refreshTrustedCache()
            self.notifyDeviceList()
        }
    }

    func displayMode(for deviceId: Data) -> DisplayMode {
        var mode = DisplayModePolicy.defaultMode
        onQueue {
            if let session = self.sessions.values.first(where: { $0.deviceId == deviceId }) {
                mode = session.displayMode
            } else if let trusted = try? self.store.get(deviceId: deviceId) {
                mode = trusted.displayMode
            }
        }
        return mode
    }

    func hello(for deviceId: Data) -> HelloMessage? {
        var hello: HelloMessage?
        onQueue {
            hello = self.sessions.values.first { $0.deviceId == deviceId }?.hello
        }
        return hello
    }

    func deviceName(for deviceId: Data) -> String? {
        var name: String?
        onQueue {
            if let session = self.sessions.values.first(where: { $0.deviceId == deviceId }) {
                name = session.deviceName
            } else if let trusted = try? self.store.get(deviceId: deviceId) {
                name = trusted.name
            }
        }
        return name
    }

    struct ReadySessionSnapshot {
        var deviceId: Data
        var hello: HelloMessage
        var displayMode: DisplayMode
        var deviceName: String
    }

    func sessionSnapshot(for receiverID: ReceiverID) -> ReadySessionSnapshot? {
        var snap: ReadySessionSnapshot?
        onQueue {
            guard let key = self.receiverIDs.first(where: { $0.value == receiverID })?.key,
                  let session = self.sessions[key],
                  let deviceId = session.deviceId,
                  let hello = session.hello else { return }
            snap = ReadySessionSnapshot(
                deviceId: deviceId,
                hello: hello,
                displayMode: session.displayMode,
                deviceName: session.deviceName
            )
        }
        return snap
    }

    func disconnectDevice(deviceId: Data) {
        onQueue {
            for (key, session) in self.sessions where session.deviceId == deviceId {
                if let connection = self.connections[key] {
                    let out = session.disconnect(reason: .disconnectedByMac)
                    self.applyOutput(out, key: key, connection: connection)
                    connection.cancel()
                }
            }
            self.notifyDeviceList()
        }
    }

    func forgetDevice(deviceId: Data) {
        onQueue {
            self.clipboardHub.forget(deviceId: deviceId)
            self.clipboardPoller?.sync()
            let deleted = self.trustLifecycle.forget(deviceId: deviceId)
            self.fileTransferSettings.forget(deviceId: deviceId)
            AdbInputBridge.clearOptIn(for: deviceId)
            for (key, session) in self.sessions where session.deviceId == deviceId {
                if let connection = self.connections[key] {
                    let out = session.disconnect(reason: .trustRevoked)
                    self.applyOutput(out, key: key, connection: connection)
                    connection.cancel()
                }
            }
            self.refreshTrustedCache()
            self.notifyDeviceList()
            if !deleted {
                let failed = self.onForgetFailed
                DispatchQueue.main.async { failed?(deviceId) }
            }
        }
    }

    func deviceRows() -> [DeviceRow] {
        var rows: [DeviceRow] = []
        onQueue {
            let connected: [ConnectedDeviceSnapshot] = self.sessions.values.compactMap { session in
                guard let deviceId = session.deviceId, session.state != .closed else {
                    return nil
                }
                guard session.isPendingApproval || session.isReady else { return nil }
                return ConnectedDeviceSnapshot(
                    deviceId: deviceId,
                    name: session.deviceName,
                    address: session.remoteAddress,
                    transport: session.transport,
                    permission: session.permission,
                    isPending: session.isPendingApproval,
                    displayMode: session.displayMode
                )
            }
            let extendCap = self.extendCapReachedProvider?() ?? false
            let settings = self.fileTransferSettings!
            // Cache only — Keychain I/O must not run on the 1 Hz menu / SIGTERM path.
            rows = DeviceListPresenter.rows(
                connected: connected,
                trusted: self.trustedCache,
                extendCapReached: extendCap,
                filesEnabled: { settings.isEnabled(deviceId: $0) }
            )
        }
        return rows
    }

    /// Produces an immutable Control Center snapshot in one async queue pass (zero main-thread sync hops).
    func fetchHostSnapshot(
        extendCapReached: Bool,
        completion: @escaping @Sendable (HostSnapshot) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else {
                completion(.empty)
                return
            }
            var sessionInputs: [HostSnapshotSessionInput] = []
            for session in self.sessions.values {
                guard let deviceId = session.deviceId, session.state != .closed else {
                    continue
                }
                let fileHandler = session.controlDispatcher?.capabilityHandler(
                    id: ControlCapabilityId.fileTransfer
                ) as? FileTransferHandler
                sessionInputs.append(
                    HostSnapshotSessionInput(
                        deviceId: deviceId,
                        deviceName: session.deviceName,
                        remoteAddress: session.remoteAddress,
                        transport: session.transport,
                        permission: session.permission,
                        isPendingApproval: session.isPendingApproval,
                        isReady: session.isReady,
                        displayMode: session.displayMode,
                        fileTransferNegotiated: self.fileTransferNegotiated(on: session),
                        hello: session.hello,
                        latencyMs: session.controlDispatcher?.lastRttMs,
                        transferSnapshots: fileHandler?.transferSnapshots() ?? []
                    )
                )
            }
            let settings = self.fileTransferSettings!
            let snapshot = HostSnapshot.build(
                sessions: sessionInputs,
                trusted: self.trustedCache,
                extendCapReached: extendCapReached,
                isClipboardPaused: self.clipboardHub.paused,
                pairingWindowRemaining: self.policy.windowSnapshot(
                    now: self.monotonic()
                ).remainingSeconds,
                telemetryByDevice: self.deviceTelemetryCache,
                filesEnabled: { settings.isEnabled(deviceId: $0) },
                clipboardMode: { deviceId, record in
                    if let attached = self.clipboardHub.devices[deviceId] {
                        return attached.mode
                    }
                    if let record {
                        return self.clipboardConsent.mode(for: deviceId, record: record)
                    }
                    return .off
                },
                notificationsEnabled: { deviceId, record in
                    self.notificationPreferences.consent(for: deviceId, record: record) == .on
                },
                notificationPreview: { deviceId in
                    self.notificationPreferences.previewMode(for: deviceId)
                }
            )
            completion(snapshot)
        }
    }

    private func wireFileConsentPrompter() {
        let callback = onFileOfferPrompt
        fileConsentPrompter.onPrompt = { [weak self] label, names, count, total, risky, respond in
            guard let callback else {
                respond(.decline)
                return
            }
            // AppDelegate typically hops to main; wrap respond onto the network queue
            // so pending consent outbound is flushed via pump.
            callback(label, names, count, total, risky) { decision in
                self?.queue.async {
                    respond(decision)
                    self?.pumpAllFileTransfersOnQueue()
                }
            }
        }
        fileConsentPrompter.onCancelPrompt = { [weak self] in
            DispatchQueue.main.async {
                self?.onFileOfferCancelled?()
            }
        }
    }

    /// Dismiss the file-consent panel when the offer is cancelled/expired.
    var onFileOfferCancelled: (() -> Void)?

    private func pumpAllFileTransfersOnQueue() {
        for (key, session) in sessions {
            guard let connection = connections[key] else { continue }
            let out = session.pumpFileTransfer()
            if !out.framesToSend.isEmpty || out.closeConnection || !out.events.isEmpty {
                applyOutput(out, key: key, connection: connection)
            }
        }
    }

    private func fileTransferNegotiated(on session: HostSession) -> Bool {
        guard let dispatcher = session.controlDispatcher,
              let handler = dispatcher.capabilityHandler(
                id: ControlCapabilityId.fileTransfer
              ) as? FileTransferHandler
        else { return false }
        return handler.negotiated?.canSend == true
    }

    private func offerFilesOnQueue(_ urls: [URL], session: HostSession) {
        guard let dispatcher = session.controlDispatcher,
              let handler = dispatcher.capabilityHandler(
                id: ControlCapabilityId.fileTransfer
              ) as? FileTransferHandler,
              handler.negotiated?.canSend == true,
              let deviceId = session.deviceId,
              fileTransferSettings.isEnabled(deviceId: deviceId)
        else { return }
        var locals: [FileTransferSender.LocalFile] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                  !isDir.boolValue,
                  let source = try? UrlFileSource(url: url)
            else { continue }
            locals.append(
                FileTransferSender.LocalFile(
                    source: source,
                    name: url.lastPathComponent,
                    mime: "application/octet-stream"
                )
            )
        }
        guard !locals.isEmpty else { return }
        handler.deviceLabel = session.deviceName
        handler.offerFiles(locals, context: dispatcher)
        if let entry = sessions.first(where: { $0.value === session }),
           let connection = connections[entry.key] {
            let out = session.pumpFileTransfer()
            applyOutput(out, key: entry.key, connection: connection)
        }
    }

    // MARK: - Queue helpers

    private func onQueue(_ work: @escaping () -> Void) {
        ReentrantDispatch.sync(on: queue, key: queueKey, execute: work)
    }

    private func startOnQueue() {
        do {
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = 3
            tcp.keepaliveInterval = 2
            tcp.keepaliveCount = 3
            tcp.connectionDropTime = 10
            let params = NWParameters(tls: nil, tcp: tcp)
            params.allowLocalEndpointReuse = true
            params.acceptLocalOnly = false
            params.includePeerToPeer = true

            listener = try NWListener(using: params, on: NWEndpoint.Port(integerLiteral: port))
            listener?.service = Self.makeBonjourService(
                computerName: HostSupport.computerName(),
                hostPub: self.identity.publicKey,
                crypto: self.crypto
            )
            listener?.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection)
            }
            listener?.stateUpdateHandler = { state in
                print("Server state: \(state)")
            }
            listener?.start(queue: queue)
            print("Starting server on port \(port)...")
            let keeper = ADBReverseKeeper(port: port, queue: queue)
            keeper.start()
            reverseKeeper = keeper
            startSendWatchdog()
            startTickTimer()
            refreshTrustedCache()
            if !keychainAvailable {
                let notice = onSecurityNotice
                DispatchQueue.main.async {
                    notice?(
                        "Can't save trusted devices (Keychain unavailable)"
                    )
                }
            }
        } catch {
            print("Failed to start server: \(error)")
        }
    }

    private func stopOnQueue() {
        // No Keychain I/O — SIGTERM must not stall on SecItem*.
        reverseKeeper?.stop()
        reverseKeeper = nil
        watchdogTimer?.cancel()
        watchdogTimer = nil
        tickTimer?.cancel()
        tickTimer = nil
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        sessions.removeAll()
        receiverIDs.removeAll()
        pendingSendStarted.removeAll()
        timedOutKeys.removeAll()
        print("Server stopped")
    }

    private func refreshTrustedCache() {
        do {
            trustedCache = try store.list()
        } catch {
            // Keep last good cache; callers may retry. Do not block quit.
        }
    }

    private func handleNewConnection(_ connection: NWConnection) {
        print("New connection from \(connection.endpoint)")
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self = self, let connection = connection else { return }
            switch state {
            case .ready:
                let key = ObjectIdentifier(connection)
                let address = self.endpointAddress(connection.endpoint)
                guard self.budget.tryAdmit(address: address) else {
                    print("Connection budget exceeded for \(address)")
                    connection.cancel()
                    return
                }
                let transport = DeviceTransport.infer(fromAddress: address)
                let session = HostSession(
                    remoteAddress: address,
                    transport: transport,
                    sessionToken: key,
                    identity: self.identity,
                    crypto: self.crypto,
                    aead: self.crypto,
                    store: self.store,
                    policy: self.policy,
                    incoming: self.incomingPolicy,
                    qrSessions: self.qrSessions,
                    denylist: self.denylist,
                    trustChanges: self.trustChanges,
                    now: self.monotonic(),
                    releaseUnauth: { [weak self] addr in
                        self?.budget.release(address: addr)
                    },
                    controlHandlers: self.makeControlHandlers(),
                    controlRegistry: self.controlRegistry,
                    bulkArbiter: self.bulkArbiter
                )
                self.apply(options: self.qrPanelOptions, to: session)
                self.connections[key] = connection
                self.sessions[key] = session
                self.receiverIDs[key] = UUID().uuidString
                self.startReceiving(connection)
            case .failed(let error):
                DuetooLog.log("Connection failed: \(error)")
                connection.cancel()
                self.drop(connection, reason: .closed)
            case .cancelled:
                DuetooLog.log("Connection cancelled")
                self.drop(connection, reason: .closed)
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func startReceiving(_ connection: NWConnection) {
        connection.receive(
            minimumIncompleteLength: 1,
            maximumLength: 65536
        ) { [weak self, weak connection] data, _, isComplete, error in
            guard let self = self, let connection = connection else { return }
            if let data = data, !data.isEmpty {
                self.handleReceivedData(data, on: connection)
            }
            if let error = error {
                DuetooLog.log("Receive error: \(error)")
                connection.cancel()
                return
            }
            if isComplete {
                DuetooLog.log("Receive EOF (peer closed)")
                connection.cancel()
                return
            }
            self.startReceiving(connection)
        }
    }

    private func drop(_ connection: NWConnection, reason: ReceiverDisconnectReason) {
        let key = ObjectIdentifier(connection)
        let wasReady = sessions[key]?.isReady == true
        let wasPending = sessions[key]?.isPendingApproval == true
        let receiverID = receiverIDs[key]
        let deviceId = sessions[key]?.deviceId
        let effective: ReceiverDisconnectReason =
            timedOutKeys.contains(key) ? .timedOut : reason
        connections.removeValue(forKey: key)
        if let session = sessions.removeValue(forKey: key) {
            policy.clearPending(session: session.sessionToken)
            session.transportDidClose()
        }
        receiverIDs.removeValue(forKey: key)
        pendingSendStarted.removeValue(forKey: key)
        timedOutKeys.remove(key)
        if wasReady, let receiverID {
            let callback = onReceiverDisconnected
            DispatchQueue.main.async { callback?(receiverID, deviceId, effective) }
        }
        if wasReady || wasPending {
            notifyDeviceList()
        }
    }

    private func handleReceivedData(_ data: Data, on connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        guard let session = sessions[key] else { return }
        // Live panel toggles must win at QR_PROOF / approval time (FR-088).
        apply(options: qrPanelOptions, to: session)
        let becameReady = !session.isReady
        let result = session.receive(data, now: monotonic())
        applyOutput(result, key: key, connection: connection, becameReady: becameReady)
        if result.closeConnection {
            emitPromotedIncomingPromptIfNeeded()
        }
    }

    private func applyOutput(
        _ result: HostSessionOutput,
        key: ObjectIdentifier,
        connection: NWConnection,
        becameReady: Bool = false
    ) {
        let session = sessions[key]
        for (index, frame) in result.framesToSend.enumerated() {
            let token = result.completions[index]
            connection.send(content: frame, completion: .contentProcessed { [weak self, weak connection] error in
                if let error = error {
                    print("Send error: \(error)")
                    connection?.cancel()
                    if let self, let connection {
                        self.queue.async { self.drop(connection, reason: .closed) }
                    }
                } else if let token, let self, let connection {
                    self.queue.async { self.confirmSend(token: token, on: connection) }
                }
            })
        }
        for event in result.events {
            switch event {
            case .authenticated(
                let hello, let reply, _, let deviceId, _, _, let trigger
            ):
                refreshTrustedCache()
                let negotiatedCallback = onNegotiated
                let autoStart = onAutoStart
                let startStreaming = session?.startStreamingImmediately
                    ?? qrPanelOptions.startStreamingImmediately
                let negotiatedDeviceId = deviceId.isEmpty ? nil : deviceId
                DispatchQueue.main.async {
                    negotiatedCallback?(hello, reply, negotiatedDeviceId)
                    autoStart?(trigger, startStreaming)
                }
                if case .ack = reply,
                   becameReady || (session?.isReady == true),
                   let receiverID = receiverIDs[key],
                   let deviceId = session?.deviceId {
                    let readyCount = self.sessions.values.filter(\.canReceiveVideo).count
                    if readyCount > DisplayModePolicy.maxReadyReceivers {
                        let herr = AuthFrames.encodeHerr(
                            version: Handshake.version,
                            code: .tooManyReceivers
                        )
                        connection.send(
                            content: herr,
                            completion: .contentProcessed { _ in }
                        )
                        let cap = onReadyReceiverCapExceeded
                        DispatchQueue.main.async { cap?(deviceId) }
                        connection.cancel()
                    } else {
                        if let modeFrame = session?.sealedDisplayModeNotify() {
                            connection.send(
                                content: modeFrame,
                                completion: .contentProcessed { _ in }
                            )
                        }
                        let ready = onReceiverReady
                        let helloCopy = hello
                        DispatchQueue.main.async {
                            ready?(receiverID, deviceId, helloCopy)
                        }
                    }
                }
                notifyDeviceList()
            case .needsIncomingPrompt(
                let deviceId, let name, let address, let transport, let deadline, let queued
            ):
                lastEmittedIncomingPromptKey = key
                let request = IncomingPromptRequest(
                    deviceId: deviceId,
                    name: name,
                    address: address,
                    transport: transport,
                    deadlineNanos: deadline,
                    queuedCount: queued,
                    sessionKey: key
                )
                let callback = onIncomingPrompt
                DispatchQueue.main.async { callback?(request) }
                notifyDeviceList()
            case .needsPairingPanel(
                let deviceId, let name, let address, let transport, _, let deadline
            ):
                let request = PairingPanelRequest(
                    deviceId: deviceId,
                    name: name,
                    address: address,
                    transport: transport,
                    deadlineNanos: deadline,
                    sessionKey: key
                )
                let callback = onPairingRequest
                DispatchQueue.main.async { callback?(request) }
                notifyDeviceList()
            case .permissionChanged:
                refreshTrustedCache()
                notifyDeviceList()
            case .shouldReleaseMouse:
                // Order after queued touches: drain injectQueue first, then main.
                let release = onReleaseMouse
                injectQueue.async {
                    DispatchQueue.main.async { release?() }
                }
            case .securityLog(let message):
                DuetooLog.log(message)
            case .closed:
                notifyDeviceList()
            case .controlStateChanged(let state):
                DuetooLog.log("control channel \(state)")
            }
        }
        if !result.touches.isEmpty {
            moves.add(result.touches)
            let touch = onTouchEvent
            let deviceId = session?.deviceId
            injectQueue.async { [weak self] in
                guard let self = self else { return }
                let events = self.moves.drain()
                DispatchQueue.main.async {
                    for event in events { touch?(event, deviceId) }
                }
            }
        }
        if result.closeConnection {
            connection.cancel()
        }
    }

    private func broadcastOnQueue(_ videoData: Data, onlyDeviceIds: Set<Data>?) {
        let now = monotonic()
        for (key, connection) in Array(connections) {
            guard let session = sessions[key], session.canReceiveVideo else {
                continue
            }
            if let onlyDeviceIds {
                guard let deviceId = session.deviceId,
                      onlyDeviceIds.contains(deviceId) else {
                    continue
                }
            }
            // Spec 015 / FR-013: seal per session key (never fan-out one blob).
            let encoded = session.encodeVideo(videoData)
            let packet: Data
            switch encoded {
            case .sealed(let data):
                packet = data
            case .dropAndRequestKeyframe:
                onRequestKeyframe?(session.deviceId)
                continue
            case .unavailable:
                continue
            }
            if let started = pendingSendStarted[key],
               sendWatchdog.isTimedOut(startedAt: started, now: now) {
                cancelForSendTimeout(key: key, connection: connection)
                continue
            }
            if pendingSendStarted[key] == nil {
                pendingSendStarted[key] = now
            }
            let videoToken = session.trackVideoSend(bytes: packet.count)
            connection.send(
                content: packet,
                completion: .contentProcessed { [weak self, weak connection] error in
                    guard let self = self else { return }
                    self.queue.async {
                        guard let connection = connection else { return }
                        let key = ObjectIdentifier(connection)
                        self.pendingSendStarted.removeValue(forKey: key)
                        if error != nil {
                            DuetooLog.log("Send error: \(String(describing: error))")
                            connection.cancel()
                        } else {
                            self.confirmSend(token: videoToken, on: connection)
                        }
                    }
                }
            )
        }
    }

    /// Feeds a confirmed send back into the session's accounting and releases held bulk.
    private func confirmSend(token: UInt64, on connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        guard let session = sessions[key] else { return }
        let out = session.sendDidComplete(token: token)
        if !out.framesToSend.isEmpty || out.closeConnection || !out.events.isEmpty {
            applyOutput(out, key: key, connection: connection)
        }
    }

    private func startSendWatchdog() {
        watchdogTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.checkPendingSends() }
        watchdogTimer = timer
        timer.resume()
    }

    private func startTickTimer() {
        tickTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // 50 ms keeps Spec 021 DATA/credit pumping responsive; pairing uses absolute deadlines.
        timer.schedule(deadline: .now() + 0.05, repeating: 0.05)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now = self.monotonic()
            var promoted = false
            for (key, session) in Array(self.sessions) {
                guard let connection = self.connections[key] else { continue }
                let out = session.tick(now: now)
                if !out.framesToSend.isEmpty || out.closeConnection || !out.events.isEmpty {
                    self.applyOutput(out, key: key, connection: connection)
                    if out.closeConnection { promoted = true }
                }
                if let dispatcher = session.controlDispatcher,
                   dispatcher.channelState == .ready {
                    let lastPing = self.lastPingSentNanos[key] ?? 0
                    if now &- lastPing >= 5_000_000_000 {
                        self.lastPingSentNanos[key] = now
                        dispatcher.sendPing()
                        let pingOut = session.flushControl()
                        if !pingOut.framesToSend.isEmpty {
                            self.applyOutput(pingOut, key: key, connection: connection)
                        }
                    }
                }
            }
            if promoted {
                self.emitPromotedIncomingPromptIfNeeded()
            }
            _ = self.policy.windowSnapshot(now: now)
        }
        tickTimer = timer
        timer.resume()
    }

    private func checkPendingSends() {
        let now = monotonic()
        for (key, started) in pendingSendStarted {
            guard sendWatchdog.isTimedOut(startedAt: started, now: now),
                  let connection = connections[key] else { continue }
            cancelForSendTimeout(key: key, connection: connection)
        }
    }

    private func cancelForSendTimeout(key: ObjectIdentifier, connection: NWConnection) {
        DuetooLog.log("Send ack watchdog timed out; dropping connection")
        timedOutKeys.insert(key)
        pendingSendStarted.removeValue(forKey: key)
        connection.cancel()
    }

    private func notifyDeviceList() {
        ReentrantDispatch.asyncNotify(onDeviceListChanged)
    }

    private func endpointAddress(_ endpoint: NWEndpoint) -> String {
        if case .hostPort(let host, _) = endpoint {
            return "\(host)"
        }
        return "\(endpoint)"
    }
}

extension HostSupport {
    static func computerName() -> String {
        Host.current().localizedName ?? "Mac"
    }
}

extension NetworkServer {
    /// Spec 017 — `_duetoo._tcp` instance name + TXT (`dn`, `id`, `v`).
    static func makeBonjourService(
        computerName: String,
        hostPub: Data,
        crypto: PairingCryptoProvider
    ) -> NWListener.Service {
        let instance = DiscoveryTxt.sanitizeInstanceName(computerName)
        let fp = PairingCrypto.hostFingerprint(crypto: crypto, hostPub: hostPub)
        let txtMap = DiscoveryTxt.encode(
            displayName: computerName,
            hostIdHex: DiscoveryTxt.hostIdHex(fingerprint: fp)
        )
        var txt = NWTXTRecord()
        for (key, value) in txtMap {
            txt[key] = value
        }
        return NWListener.Service(
            name: instance,
            type: "_duetoo._tcp",
            txtRecord: txt
        )
    }
}
// swiftlint:enable file_length type_body_length function_body_length cyclomatic_complexity
