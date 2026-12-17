// swiftlint:disable file_length type_body_length
import Cocoa
import VideoToolbox
import DuetooCore

// Spec 012 adds pairing/device-menu wiring onto Spec 011 lifecycle.
@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    var virtualDisplayManager: VirtualDisplayManager?
    var screenCaptureManager: ScreenCaptureManager?
    var pipelineHub: DisplayPipelineHub?
    var networkServer: NetworkServer?
    private var touchInjector: TouchInjector?

    var isStreaming = false
    private var lastHello: HelloMessage?
    /// Capture size currently driving the primary Mirror pipeline (menu label).
    private var streamingPlan: DisplayPlan?
    var chosenProfile: ChosenProfile = .baseline(level: 31)
    /// Spec 016 Phase C — AVC or HEVC for the next capture/encode.
    /// Last-seen codec (menu/logging only). Capture uses `codecsByDevice`.
    var streamCodec: StreamCodec = .avc
    /// Spec 016 — per-device negotiated codec (not a global last-writer).
    var codecsByDevice: [Data: StreamCodec] = [:]
    /// Spec 016 Decision 6 — Energy / Balanced / Sharp (next stream start).
    var qualityPreset: QualityPreset = QualityPreset.load()
    private var lifecycle = StreamLifecycle()
    private var signalSources: [DispatchSourceSignal] = []
    private var teardownTask: Task<Void, Never>?
    private let quitController = HostQuitController()
    /// Bumps so an in-flight auto-stop cannot remove a newer display.
    var sessionGeneration = 0
    private var startGate = DeferredStartGate<StreamStartRequest>()

    private struct StreamStartRequest: Equatable {
        let width: Int
        let height: Int
        let scale: Int
    }
    /// Spec 013 Decision 5 — off unless UserDefaults `duetoo.latencyProbe` is set.
    var latencyProbeEnabled: Bool = UserDefaults.standard.bool(
        forKey: CaptureQueueConfig.latencyProbeUserDefaultsKey
    )
    var screenParamsObserver: NSObjectProtocol?
    var displayReconcileDebouncer = DisplayReconcileDebouncer()
    var displayReconcileTrailingWork: DispatchWorkItem?
    private var pairingPanel: PairingPanelController?
    private var incomingPrompt: IncomingRequestPromptController?
    private var keychainNotice: String?
    private var menuRefreshTimer: Timer?
    private var incomingRequestsPaused: Bool {
        get { UserDefaults.standard.bool(forKey: "duetoo.pauseIncomingRequests") }
        set { UserDefaults.standard.set(newValue, forKey: "duetoo.pauseIncomingRequests") }
    }

    private var isTerminating: Bool { quitController.isTerminating }

    /// Spec §8.1 — survive listener restart (forget denylist, cooldowns, window).
    private let pairingPolicy = PairingPolicy()
    private let incomingPolicy = IncomingRequestPolicy()
    private let deviceDenylist = DeviceDenylist()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        virtualDisplayManager = VirtualDisplayManager()
        touchInjector = TouchInjector()
        wireQuitController()
        // SIGTERM/SIGINT: never NSApp.terminate (nested runloop deadlock).
        signalSources = quitController.installSignals()
        startNetworkServer()
        observeTestCommands()
        observeDisplayConfigurationChanges()
        DuetooLog.log("Duetoo launched, listening on 7100")
    }

    deinit {
        if let screenParamsObserver {
            NotificationCenter.default.removeObserver(screenParamsObserver)
        }
    }

    func applicationShouldTerminate(
        _ sender: NSApplication
    ) -> NSApplication.TerminateReply {
        quitController.beginAppKitQuit()
    }

    private func wireQuitController() {
        quitController.onSnapshotAndMark = { [weak self] in
            guard let self else { return HostQuitController.Snapshot() }
            let snap = HostQuitController.Snapshot(
                capture: self.screenCaptureManager,
                display: self.virtualDisplayManager,
                server: self.networkServer
            )
            self.screenCaptureManager = nil
            self.isStreaming = false
            self.networkServer = nil
            _ = self.lifecycle.handle(.hostTerminating)
            return snap
        }
        quitController.onAppKitTeardown = { [weak self] in
            await self?.performHostTermination()
        }
        quitController.onWatchdogForce = { [weak self] in
            self?.virtualDisplayManager?.removeDisplay()
            self?.networkServer?.stop()
            self?.networkServer = nil
        }
    }

    @MainActor
    private func performHostTermination() async {
        if let pending = teardownTask { await pending.value }
        let capture = screenCaptureManager
        screenCaptureManager = nil
        isStreaming = false
        await capture?.stopCapture()
        applyRemoveVirtualDisplay(expectedGeneration: nil)
        let effects = lifecycle.handle(.hostTerminating)
        await applyEffects(
            effects,
            restartListener: false,
            generation: sessionGeneration
        )
        networkServer?.stop()
        networkServer = nil
    }

    /// Lets a local test post start/stop without clicking the menu bar.
    private func observeTestCommands() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(
            forName: Notification.Name("com.dutoo.startStreaming"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.startStreamingHiDPI() }
        }
        center.addObserver(
            forName: Notification.Name("com.dutoo.stopStreaming"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopStreaming() }
        }
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )
        if let button = statusItem?.button {
            let image = HostSupport.loadMenuBarTemplate()
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Duetoo"
        }
        updateMenu()
    }

    func updateMenu() {
        let rows = networkServer?.deviceRows() ?? []
        let remaining = networkServer?.pairingWindowRemainingSeconds() ?? 0
        statusItem?.menu = StatusMenuBuilder.build(
            model: StatusMenuModel(
                isStreaming: isStreaming,
                plan: currentPlan(),
                deviceRows: rows,
                pairingWindowSeconds: remaining,
                keychainNotice: keychainNotice,
                incomingRequestsPaused: incomingRequestsPaused,
                latencyProbeEnabled: latencyProbeEnabled,
                qualityPreset: qualityPreset
            ),
            actions: StatusMenuActions(
                stopStreaming: #selector(stopStreaming),
                startMatched: #selector(startStreamingMatched),
                startHiDPI: #selector(startStreamingHiDPI),
                showQRCode: #selector(showQRCode),
                showAbout: #selector(showAbout),
                quit: #selector(quit),
                pairNewDevice: #selector(pairNewDevice),
                pauseIncomingRequests: #selector(togglePauseIncomingRequests),
                deviceAction: #selector(deviceMenuAction(_:)),
                toggleLatencyProbe: #selector(toggleLatencyProbe),
                setQualityPreset: #selector(setQualityPreset(_:))
            )
        )
    }

    /// Live countdown while the status menu stays open (no full rebuild).
    private func refreshPairingMenuTitle() {
        let remaining = networkServer?.pairingWindowRemainingSeconds() ?? 0
        let title = PairingMenuTitles.pairNewDevice(remainingSeconds: remaining)
        if let item = statusItem?.menu?.item(withTag: StatusMenuItemTag.pairNewDevice) {
            item.title = title
            return
        }
        updateMenu()
    }

    private func startNetworkServer() {
        let server = NetworkServer(
            port: 7100,
            policy: pairingPolicy,
            incomingPolicy: incomingPolicy,
            denylist: deviceDenylist
        )
        wireNetworkServer(server)
        server.start()
        networkServer = server
    }

    private func wireNetworkServer(_ server: NetworkServer) {
        if !server.keychainAvailable {
            keychainNotice = "Can't save trusted devices (Keychain unavailable)"
        }
        server.onNegotiated = { [weak self] hello, reply, deviceId in
            guard let self else { return }
            if case .ack(let ack) = reply {
                self.lastHello = hello
                let codec = CodecNegotiation.streamCodec(ackProfile: ack.profile)
                self.streamCodec = codec
                if let deviceId {
                    self.codecsByDevice[deviceId] = codec
                }
                self.chosenProfile = Handshake.choose(
                    CodecNegotiation.avcProfiles(from: hello)
                )
                self.updateMenu()
                DuetooLog.log(
                    "Handshake \(hello.widthPx)x\(hello.heightPx) " +
                    "codec \(codec) " +
                    "profile \(self.chosenProfile.profile) " +
                    "preset \(self.qualityPreset.rawValue)"
                )
            } else {
                DuetooLog.log("Handshake rejected")
            }
        }
        wireDisplayRouting(server)
        server.onDeviceListChanged = { [weak self] in self?.updateMenu() }
        server.onPairingRequest = { [weak self] request in
            self?.presentPairingPanel(request)
        }
        server.onIncomingPrompt = { [weak self] request in
            self?.presentIncomingPrompt(request)
        }
        server.onIncomingPromptDismissed = { [weak self] in
            self?.dismissIncomingPrompt()
        }
        server.onAutoStart = { [weak self] trigger, startStreaming in
            self?.pendingStartStreamingImmediately = startStreaming
            self?.maybeAutoStart(trigger: trigger)
        }
        server.setIncomingPaused(incomingRequestsPaused)
        wireSecurityAndMouse(server)
        startPairingMenuRefreshTimer()
    }

    private func wireDisplayRouting(_ server: NetworkServer) {
        server.extendCapReachedProvider = { [weak self] in
            self?.pipelineHub?.extendCapReached ?? false
        }
        server.onReceiverReady = { [weak self] id, deviceId, hello in
            guard let self else { return }
            self.routeLifecycle(.receiverReady(id))
            self.bindReadyReceiver(deviceId: deviceId, hello: hello)
        }
        server.onReceiverDisconnected = { [weak self] id, deviceId, reason in
            guard let self else { return }
            if let deviceId {
                self.codecsByDevice.removeValue(forKey: deviceId)
                Task { @MainActor in
                    self.pipelineHub?.release(deviceId: deviceId)
                }
            }
            switch reason {
            case .timedOut: self.routeLifecycle(.receiverTimedOut(id))
            case .closed: self.routeLifecycle(.receiverClosed(id))
            }
        }
        server.onReadyReceiverCapExceeded = { _ in
            HostSupport.showErrorAlert(DisplayModePolicy.readyReceiverCapReason)
        }
        server.onRequestKeyframe = { [weak self] deviceId in
            self?.requestKeyframeThrottled(for: deviceId)
        }
    }

    private var lastKeyframeRequestAt: Date?

    /// Route IDR to the device's bound source; throttle to avoid oversize loops.
    func requestKeyframeThrottled(for deviceId: Data?) {
        let now = Date()
        if let last = lastKeyframeRequestAt, now.timeIntervalSince(last) < 1.0 {
            return
        }
        lastKeyframeRequestAt = now
        let source: DisplaySourceID
        if let deviceId,
           let bound = pipelineHub?.sourceId(for: deviceId) {
            source = bound
        } else {
            source = .primaryMirror
        }
        pipelineHub?.requestKeyframe(for: source)
    }

    private var pendingStartStreamingImmediately = true

    private func maybeAutoStart(trigger: AutoStartTrigger) {
        let decision = AutoStartPolicy.decide(
            trigger: trigger,
            startStreamingImmediately: pendingStartStreamingImmediately,
            isStreaming: isStreaming
        )
        guard decision == .start else {
            // Already streaming — still upgrade if this client needs more pixels.
            ensureStreamingCoversClients()
            return
        }
        startStreamingMatched()
    }

    /// Spec 014 — Mirror covering upgrades happen inside DisplayPipelineHub.
    private func ensureStreamingCoversClients() {
        // Left for auto-start path when already streaming; hub bind handles size.
    }

    private func ensurePipelineHub() {
        guard pipelineHub == nil, let vdm = virtualDisplayManager else { return }
        pipelineHub = DisplayPipelineHub(
            virtualDisplayManager: vdm,
            makeCapture: { [weak self] displayID, generation, plan, codec in
                guard let self else {
                    return ScreenCaptureManager(
                        displayID: displayID,
                        profileLevel: kVTProfileLevel_H264_Baseline_AutoLevel,
                        frameRate: 60,
                        capturePixelWidth: plan.pixelWidth,
                        capturePixelHeight: plan.pixelHeight
                    )
                }
                return self.makeScreenCapture(
                    displayID: displayID,
                    generation: generation,
                    plan: plan,
                    codec: codec
                )
            },
            codecForSource: { [weak self] sourceId, bindings in
                guard let self else { return .avc }
                return SessionCodecPolicy.codec(
                    for: sourceId,
                    bindings: bindings,
                    codecsByDevice: self.codecsByDevice,
                    fallback: .avc
                )
            },
            sendVideo: { [weak self] data, deviceIds in
                self?.networkServer?.send(videoData: data, toDeviceIds: deviceIds)
            },
            onAlert: { message in
                HostSupport.showErrorAlert(message)
            }
        )
        networkServer?.onTouchEvent = { [weak self] event, deviceId in
            self?.injectTouch(event, from: deviceId)
        }
    }

    /// Spec 019 — input only lands on the display bound to its own device.
    private func injectTouch(_ event: TouchEvent, from deviceId: Data?) {
        let bound = deviceId.flatMap { pipelineHub?.displayID(for: $0) }
        switch TouchTargetPolicy.decide(
            deviceId: deviceId,
            boundDisplayID: bound.map { UInt32($0) }
        ) {
        case .inject(let displayID):
            touchInjector?.injectTouch(event, displayID: CGDirectDisplayID(displayID))
        case .drop:
            break
        }
    }

    private func bindReadyReceiver(deviceId: Data, hello: HelloMessage) {
        guard isStreaming else { return }
        ensurePipelineHub()
        let mode = networkServer?.displayMode(for: deviceId) ?? .mirror
        let plan = planForHello(hello)
        let name = networkServer?.deviceRows()
            .first { $0.deviceId == deviceId }?.name ?? "Device"
        let result = pipelineHub?.bindReady(
            deviceId: deviceId,
            mode: mode,
            plan: plan,
            deviceName: name
        )
        if result?.binding != nil {
            streamingPlan = pipelineHub?.binder.mirrorCoveringPlan() ?? plan
            updateMenu()
        }
    }

    @MainActor
    private func applyDisplayMode(deviceId: Data, mode: DisplayMode) {
        networkServer?.setDisplayMode(deviceId: deviceId, mode: mode)
        guard isStreaming else {
            updateMenu()
            return
        }
        ensurePipelineHub()
        let plan: DisplayPlan
        if let hello = networkServer?.hello(for: deviceId) {
            plan = planForHello(hello)
        } else {
            plan = streamingPlan ?? .fallback
        }
        _ = pipelineHub?.setMode(deviceId: deviceId, to: mode, plan: plan)
        streamingPlan = pipelineHub?.binder.mirrorCoveringPlan() ?? streamingPlan
        updateMenu()
    }

    private func wireSecurityAndMouse(_ server: NetworkServer) {
        server.onSecurityNotice = { [weak self] message in
            self?.keychainNotice = message
            self?.updateMenu()
        }
        server.onForgetFailed = { [weak self] _ in
            self?.keychainNotice =
                "Couldn't remove trusted device from Keychain (still blocked)"
            self?.updateMenu()
        }
        server.onReleaseMouse = { [weak self] in
            self?.touchInjector?.releaseIfDragging()
        }
    }

    private func startPairingMenuRefreshTimer() {
        menuRefreshTimer?.invalidate()
        // .common keeps firing during NSMenu event tracking.
        menuRefreshTimer = CommonModeTimer.scheduleRepeating(every: 1) { [weak self] _ in
            // Always refresh title so 0:01 → "Pair New Device…" is visible live.
            self?.refreshPairingMenuTitle()
        }
    }

    @objc private func pairNewDevice() {
        networkServer?.openPairingWindow()
        incomingRequestsPaused = false
        presentProactivePairingPanel()
        updateMenu()
        DuetooLog.log("Waiting for new device — connect within 2 minutes")
    }

    @objc private func togglePauseIncomingRequests() {
        incomingRequestsPaused.toggle()
        networkServer?.setIncomingPaused(incomingRequestsPaused)
        updateMenu()
    }

    private func presentProactivePairingPanel() {
        pairingPanel?.markResolved()
        pairingPanel?.close()
        let remaining = networkServer?.pairingWindowRemainingSeconds() ?? 120
        let deadline = DispatchTime.now().uptimeNanoseconds &+ remaining * 1_000_000_000
        let qr = networkServer?.createQrSession()
        let qrDeadline = DispatchTime.now().uptimeNanoseconds &+ 90_000_000_000
        let panel = PairingPanelController(
            request: nil,
            openReason: .pairNewDevice,
            qrURI: qr?.uri,
            pairingDeadlineNanos: deadline,
            qrDeadlineNanos: qrDeadline,
            onSubmit: { [weak self] key, code, permission, remember, startStreaming in
                self?.handlePairingSubmit(
                    key: key,
                    code: code,
                    permission: permission,
                    remember: remember,
                    startStreaming: startStreaming
                )
            },
            onReject: { [weak self] key in
                self?.invalidateQrAndClearPanel()
                self?.networkServer?.rejectPairing(sessionKey: key)
                self?.updateMenu()
            },
            onNewQRCode: { [weak self] in
                self?.refreshProactiveQrCode()
            },
            onOptionsChanged: { [weak self] permission, remember, startStreaming in
                self?.syncQrPanelOptions(
                    permission: permission,
                    remember: remember,
                    startStreaming: startStreaming
                )
            },
            onDismiss: { [weak self] in
                // Closing QR / Pair New Device must not leave a stale QR token
                // that busy-rejects later unknown devices.
                self?.invalidateQrAndClearPanel()
            }
        )
        pairingPanel = panel
        panel.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        syncQrPanelOptions(
            permission: .viewOnly,
            remember: true,
            startStreaming: true
        )
    }

    private func invalidateQrAndClearPanel() {
        networkServer?.invalidateQrSession()
        pairingPanel = nil
    }

    private func refreshProactiveQrCode() {
        guard let created = networkServer?.createQrSession() else { return }
        let deadline = DispatchTime.now().uptimeNanoseconds &+ 90_000_000_000
        pairingPanel?.updateQR(uri: created.uri, deadlineNanos: deadline)
    }

    private func syncQrPanelOptions(
        permission: DevicePermission,
        remember: Bool,
        startStreaming: Bool
    ) {
        pendingStartStreamingImmediately = startStreaming
        networkServer?.setQrPanelOptions(
            QrPanelOptions(
                permission: permission,
                remember: remember,
                startStreamingImmediately: startStreaming
            )
        )
    }

    private func presentPairingPanel(_ request: PairingPanelRequest) {
        pairingPanel?.markResolved()
        pairingPanel?.close()
        closeIncomingPrompt()
        let panel = PairingPanelController(
            request: request,
            openReason: .incomingAccept,
            qrURI: nil,
            pairingDeadlineNanos: request.deadlineNanos,
            qrDeadlineNanos: nil,
            onSubmit: { [weak self] key, code, permission, remember, startStreaming in
                self?.handlePairingSubmit(
                    key: key,
                    code: code,
                    permission: permission,
                    remember: remember,
                    startStreaming: startStreaming
                )
            },
            onReject: { [weak self] key in
                self?.networkServer?.rejectPairing(sessionKey: key)
                self?.pairingPanel = nil
                self?.updateMenu()
            },
            onNewQRCode: nil,
            onOptionsChanged: { [weak self] permission, remember, startStreaming in
                self?.syncQrPanelOptions(
                    permission: permission,
                    remember: remember,
                    startStreaming: startStreaming
                )
            }
        )
        pairingPanel = panel
        panel.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func handlePairingSubmit(
        key: ObjectIdentifier,
        code: String,
        permission: DevicePermission,
        remember: Bool,
        startStreaming: Bool
    ) {
        syncQrPanelOptions(
            permission: permission,
            remember: remember,
            startStreaming: startStreaming
        )
        networkServer?.setQrApprovalOptions(
            sessionKey: key,
            permission: permission,
            remember: remember,
            startStreamingImmediately: startStreaming
        )
        let result = networkServer?.submitPairingCode(
            sessionKey: key,
            code: code,
            permission: permission,
            remember: remember
        ) ?? .notPending
        switch pairingPanelDecision(for: result) {
        case .keepOpenShowWrongCode(let triesLeft):
            pairingPanel?.showWrongCode(triesLeft: triesLeft)
        case .keepOpenInvalidInput:
            pairingPanel?.showInvalidInput()
        case .close:
            pairingPanel?.markResolved()
            pairingPanel?.close()
            pairingPanel = nil
        }
        updateMenu()
    }

    private func closeIncomingPrompt() {
        incomingPrompt?.markResolved()
        incomingPrompt?.close()
        incomingPrompt = nil
    }

    private func dismissIncomingPrompt() {
        closeIncomingPrompt()
        updateMenu()
    }

    private func presentIncomingPrompt(_ request: IncomingPromptRequest) {
        closeIncomingPrompt()
        // Debug-only opt-in (never on by default). Enables agent / lab automation
        // without weakening release pairing: requires explicit defaults or env.
        if Self.debugAutoAcceptIncomingEnabled {
            DuetooLog.log(
                "debugAutoAcceptIncoming — accepting \(request.name) " +
                "\(request.address)"
            )
            pendingStartStreamingImmediately = true
            networkServer?.acceptIncoming(sessionKey: request.sessionKey)
            updateMenu()
            return
        }
        let snapshot = IncomingPromptSnapshot(
            deviceId: request.deviceId,
            name: request.name,
            address: request.address,
            transport: request.transport,
            sessionToken: request.sessionKey,
            deadlineNanos: request.deadlineNanos,
            queuedCount: request.queuedCount
        )
        let panel = IncomingRequestPromptController(
            snapshot: snapshot,
            incomingPaused: incomingRequestsPaused,
            onAccept: { [weak self] token in
                self?.pendingStartStreamingImmediately = true
                self?.networkServer?.acceptIncoming(sessionKey: token)
                self?.incomingPrompt = nil
                self?.updateMenu()
            },
            onDecline: { [weak self] token in
                self?.networkServer?.declineIncoming(sessionKey: token)
                self?.incomingPrompt = nil
                self?.updateMenu()
            },
            onPauseToggle: { [weak self] in
                guard let self else { return }
                self.incomingRequestsPaused.toggle()
                self.networkServer?.setIncomingPaused(self.incomingRequestsPaused)
                self.incomingPrompt?.setIncomingPaused(self.incomingRequestsPaused)
                self.updateMenu()
            }
        )
        incomingPrompt = panel
        panel.showWindow(nil)
    }

    /// Explicit lab opt-in only: `defaults write com.dutoo.dutoo duetoo.debugAutoAcceptIncoming -bool YES`
    /// or launch with `DUETOO_DEBUG_AUTO_ACCEPT=1`. Off by default.
    private static var debugAutoAcceptIncomingEnabled: Bool {
        if ProcessInfo.processInfo.environment["DUETOO_DEBUG_AUTO_ACCEPT"] == "1" {
            return true
        }
        return UserDefaults.standard.bool(forKey: "duetoo.debugAutoAcceptIncoming")
    }

    @objc private func deviceMenuAction(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? DeviceMenuCommand else {
            return
        }
        switch command.action {
        case .setViewOnly:
            networkServer?.setPermission(
                deviceId: command.deviceId,
                permission: .viewOnly
            )
            touchInjector?.releaseIfDragging()
        case .setControl:
            networkServer?.setPermission(
                deviceId: command.deviceId,
                permission: .control
            )
        case .setMirror:
            Task { @MainActor in
                self.applyDisplayMode(deviceId: command.deviceId, mode: .mirror)
            }
        case .setExtend:
            Task { @MainActor in
                self.applyDisplayMode(deviceId: command.deviceId, mode: .extend)
            }
        case .disconnect:
            networkServer?.disconnectDevice(deviceId: command.deviceId)
            touchInjector?.releaseIfDragging()
        case .forget:
            networkServer?.forgetDevice(deviceId: command.deviceId)
            touchInjector?.releaseIfDragging()
        case .enterCode:
            if let request = networkServer?.pendingPairingRequest(
                deviceId: command.deviceId
            ) {
                presentPairingPanel(request)
            }
        case .reject:
            networkServer?.rejectPairing(deviceId: command.deviceId)
            pairingPanel?.markResolved()
            pairingPanel?.close()
            pairingPanel = nil
            touchInjector?.releaseIfDragging()
        }
        updateMenu()
    }

    @objc private func startStreamingMatched() {
        let plan = currentPlan()
        startStreaming(
            width: plan.logicalWidth,
            height: plan.logicalHeight,
            scale: plan.scale
        )
    }

    private func currentPlan() -> DisplayPlan {
        let hellos = networkServer?.readyClientHellos() ?? []
        if !hellos.isEmpty {
            let plans = hellos.map { planForHello($0) }
            return MultiClientDisplayPolicy.covering(plans)
        }
        guard let hello = lastHello else { return .fallback }
        return planForHello(hello)
    }

    func planForHello(_ hello: HelloMessage) -> DisplayPlan {
        DisplayPlan.matching(
            widthPx: hello.widthPx,
            heightPx: hello.heightPx,
            preset: qualityPreset,
            densityDpi: hello.densityDpi
        )
    }

    @objc func setQualityPreset(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = QualityPreset(rawValue: raw) else { return }
        qualityPreset = preset
        preset.persist()
        updateMenu()
        DuetooLog.log(
            "Quality preset → \(preset.rawValue) (applies on next stream start)"
        )
    }

    @objc private func startStreamingHiDPI() {
        startStreaming(width: 1280, height: 800, scale: 2)
    }

    private func startStreaming(width: Int, height: Int, scale: Int) {
        guard !isStreaming else { return }
        let request = StreamStartRequest(width: width, height: height, scale: scale)
        if startGate.requestStart(request) == .deferred {
            DuetooLog.log("Start streaming deferred until teardown finishes")
            return
        }
        guard HostSupport.checkPermissions() else {
            HostSupport.showPermissionAlert()
            return
        }

        sessionGeneration += 1
        let plan = DisplayPlan(logicalWidth: width, logicalHeight: height, scale: scale)
        ensurePipelineHub()
        _ = lifecycle.handle(.startRequested)
        isStreaming = true
        streamingPlan = plan
        updateMenu()
        DuetooLog.log(
            "Streaming armed: \(width)x\(height) @ \(scale)x (pipelines on bind)"
        )

        for row in networkServer?.deviceRows() ?? [] where row.status == .connected {
            if let hello = networkServer?.hello(for: row.deviceId) {
                bindReadyReceiver(deviceId: row.deviceId, hello: hello)
            }
        }
    }

    @objc private func stopStreaming() {
        routeLifecycle(.stopRequested)
    }

    func routeLifecycle(_ event: StreamLifecycle.Event) {
        if event == .stopRequested { startGate.cancelPendingStart() }
        let effects = lifecycle.handle(event)
        if effects.contains(.requestKeyframe) {
            // Per-source IDR is requested by DisplayPipelineHub on bind/join.
            screenCaptureManager?.requestKeyFrame()
            pipelineHub?.requestKeyframe(for: .primaryMirror)
        }
        let teardown = effects.filter { $0 != .requestKeyframe }
        guard !teardown.isEmpty else { return }
        let restart = teardown.contains(.keepListening)
            && teardown.contains(.closeReceiverSockets)
        let allowExit = teardown.contains(.allowExit)
        let generation = sessionGeneration
        startGate.beginTeardown()
        teardownTask = Task { @MainActor in
            await self.applyEffects(
                teardown,
                restartListener: restart && !allowExit,
                generation: generation
            )
            if let next = self.startGate.endTeardown(), !self.isTerminating {
                self.startStreaming(
                    width: next.width,
                    height: next.height,
                    scale: next.scale
                )
            }
        }
    }

    @MainActor
    private func applyEffects(
        _ effects: [StreamLifecycle.Effect],
        restartListener: Bool,
        generation: Int
    ) async {
        for effect in effects {
            DuetooLog.log("Stop streaming: effect \(effect)")
            switch effect {
            case .stopCapture:
                await applyStopCapture(expectedGeneration: generation)
            case .removeVirtualDisplay:
                applyRemoveVirtualDisplay(expectedGeneration: generation)
            case .closeReceiverSockets:
                await applyCloseReceiverSockets(restartListener: restartListener)
            case .keepListening:
                applyKeepListening()
            case .allowExit, .requestKeyframe:
                break
            }
        }
        DuetooLog.log("Stop streaming: effects applied")
    }

    @MainActor
    private func applyStopCapture(expectedGeneration: Int) async {
        guard expectedGeneration == sessionGeneration else { return }
        guard isStreaming || pipelineHub != nil || screenCaptureManager != nil else {
            return
        }
        let capture = screenCaptureManager
        screenCaptureManager = nil
        isStreaming = false
        streamingPlan = nil
        updateMenu()
        DuetooLog.log("Stop streaming: begin")
        await pipelineHub?.stopAll()
        pipelineHub = nil
        DuetooLog.log("Stop streaming: pipelines stopped")
        if let capture {
            let stopped = await BoundedWait.run(timeout: 3) {
                await capture.stopCapture()
            }
            if !stopped { DuetooLog.log("Stop streaming: capture stop timed out") }
        }
        DuetooLog.log("Streaming stopped")
    }

    @MainActor
    private func applyRemoveVirtualDisplay(expectedGeneration: Int?) {
        if let expectedGeneration, expectedGeneration != sessionGeneration {
            return
        }
        virtualDisplayManager?.removeAllDisplays()
        networkServer?.onTouchEvent = nil
    }

    @MainActor
    private func applyCloseReceiverSockets(restartListener: Bool) async {
        if restartListener {
            networkServer?.stop()
            networkServer = nil
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !Task.isCancelled && !isTerminating {
                startNetworkServer()
            }
        } else {
            networkServer?.disconnectAllClients()
        }
    }

    @MainActor
    private func applyKeepListening() {
        if networkServer == nil && !isTerminating {
            startNetworkServer()
        }
    }

    @objc private func showQRCode() {
        guard let ip = HostSupport.localIPAddress() else { return }
        HostSupport.presentQRCodeWindow(ip: ip)
    }

    @objc private func showAbout() { HostSupport.showAboutAlert() }

    @objc private func quit() { NSApplication.shared.terminate(nil) }
}
// swiftlint:enable type_body_length
