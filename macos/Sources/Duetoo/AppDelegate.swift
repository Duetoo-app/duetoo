// swiftlint:disable file_length type_body_length
import Cocoa
import VideoToolbox
import DuetooCore

// Spec 012 adds pairing/device-menu wiring onto Spec 011 lifecycle.
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var isStatusMenuOpen = false
    private var pendingMenuUpdate = false
    var virtualDisplayManager: VirtualDisplayManager?
    var screenCaptureManager: ScreenCaptureManager?
    var pipelineHub: DisplayPipelineHub?
    var networkServer: NetworkServer?
    private var touchInjector: TouchInjector?
    private let penStylusInjector = PenStylusInjector()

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
    /// Spec 013 Decision 5 — off unless UserDefaults `duetoo.latencyProbe` is set.
    var latencyProbeEnabled: Bool = UserDefaults.standard.bool(
        forKey: CaptureQueueConfig.latencyProbeUserDefaultsKey
    )
    var screenParamsObserver: NSObjectProtocol?
    var displayReconcileDebouncer = DisplayReconcileDebouncer()
    var displayReconcileTrailingWork: DispatchWorkItem?
    private var pairingPanel: PairingPanelController?
    private var incomingPrompt: IncomingRequestPromptController?
    private var incomingFilePrompt: IncomingFilePromptController?
    private var fileDropPanel: FileDropPanelController?
    private var controlCenterController: ControlCenterWindowController?
    private var onboardingController: OnboardingWindowController?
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
    /// Spec 020 §4.12 — one hook for every feature that keeps per-device consent.
    private let trustChanges = TrustChangeBroadcaster(
        onSlowObserver: { name, _, elapsed in
            DuetooLog.log("trust: slow observer \(name) took \(elapsed / 1_000_000) ms")
        }
    )
    private let trustLogObserver = TrustChangeLogObserver { DuetooLog.log($0) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
        setupMenuBar()
        virtualDisplayManager = VirtualDisplayManager()
        touchInjector = TouchInjector()
        wireQuitController()
        // SIGTERM/SIGINT: never NSApp.terminate (nested runloop deadlock).
        signalSources = quitController.installSignals()
        startNetworkServer()
        observeTestCommands()
        observeDisplayConfigurationChanges()
        observeWindowVisibilityForDock()
        AppMainMenuBuilder.install(target: self)
        updateActivationPolicy()
        DuetooLog.log("Duetoo launched, listening on 7100")
        Task { @MainActor in
            AppUpdateStore.shared.installCrashHandlerAndFlushPending()
            await AppUpdateStore.shared.checkForUpdates()
        }
        if isOnboardingRequired {
            Task { @MainActor [weak self] in
                self?.openOnboardingGuide(initialStep: .welcome)
            }
        }
    }

    var isOnboardingRequired: Bool {
        let completed = UserDefaults.standard.bool(
            forKey: OnboardingPersistencePolicy.completedUserDefaultsKey
        )
        return OnboardingPersistencePolicy.shouldShowOnLaunch(completedFlag: completed)
    }

    private func observeWindowVisibilityForDock() {
        let previous = CastViewerRegistry.shared.onChange
        CastViewerRegistry.shared.onChange = { [weak self] in
            previous?()
            DispatchQueue.main.async {
                self?.updateActivationPolicy()
            }
        }
    }

    func updateActivationPolicy() {
        let controlCenterVisible = controlCenterController?.window?.isVisible == true
        let onboardingVisible = onboardingController?.window?.isVisible == true
        let castWindowVisible = CastViewerRegistry.shared.hasVisibleWindows
        let shouldShowInDock = controlCenterVisible || onboardingVisible || castWindowVisible
        let desired: NSApplication.ActivationPolicy = shouldShowInDock ? .regular : .accessory
        if NSApp.activationPolicy() != desired {
            NSApp.setActivationPolicy(desired)
        }
        if shouldShowInDock && !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if isOnboardingRequired {
            Task { @MainActor [weak self] in
                self?.openOnboardingGuide(initialStep: .welcome)
            }
            return true
        }
        if let castWindow = CastViewerRegistry.shared.primaryVisibleWindow {
            castWindow.makeKeyAndOrderFront(nil)
            return true
        }
        openControlCenter()
        return true
    }

    /// Spec 054 — Handles `duetoo://auth?token=...` callbacks from Web/Google SSO.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            switch AuthDeepLink.parse(url) {
            case .token(let token):
                Task { @MainActor [weak self] in
                    let ok = TrialLicenseStore.shared.applySignedToken(token)
                    if ok {
                        self?.openOnboardingGuide(initialStep: .permissions)
                    } else {
                        self?.openOnboardingGuide(initialStep: .trial)
                    }
                }
            case .error(let msg):
                Task { @MainActor [weak self] in
                    TrialLicenseStore.shared.errorMessage = msg
                    self?.openOnboardingGuide(initialStep: .trial)
                }
            case .ignored:
                break
            }
        }
    }

    @objc func showAboutFromMenu() {
        showAboutFromUI()
    }

    @objc func quitFromMenu() {
        quitFromUI()
    }

    @objc func selectQualityPresetFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = QualityPreset(rawValue: raw)
        else { return }
        setQualityPresetFromUI(preset)
    }

    @MainActor
    @objc func fitActiveCastWindow() {
        if let controller = CastViewerRegistry.shared.primaryVisibleWindow?
            .windowController as? CastViewerWindowController {
            controller.fitWindow()
        }
    }

    @MainActor
    @objc func rotateActiveCastWindow() {
        if let controller = CastViewerRegistry.shared.primaryVisibleWindow?
            .windowController as? CastViewerWindowController {
            controller.rotateAndFit()
        }
    }

    @MainActor
    @objc func toggleActiveCastWindowPin() {
        if let controller = CastViewerRegistry.shared.primaryVisibleWindow?
            .windowController as? CastViewerWindowController {
            controller.toggleAlwaysOnTop()
        }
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
            self?.startStreamingHiDPI()
        }
        center.addObserver(
            forName: Notification.Name("com.dutoo.stopStreaming"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stopStreaming()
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
        if isStatusMenuOpen {
            pendingMenuUpdate = true
            Task { @MainActor [weak self] in
                self?.controlCenterController?.refresh()
            }
            return
        }
        let rows = networkServer?.deviceRows() ?? []
        let remaining = networkServer?.pairingWindowRemainingSeconds() ?? 0
        let builtMenu = StatusMenuBuilder.build(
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
                setQualityPreset: #selector(setQualityPreset(_:)),
                showFileDrop: #selector(showFileDrop),
                openControlCenter: #selector(openControlCenter)
            )
        )
        builtMenu.delegate = self
        bindMenuTargets(builtMenu)
        statusItem?.menu = builtMenu
        Task { @MainActor [weak self] in
            self?.controlCenterController?.refresh()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu === statusItem?.menu {
            isStatusMenuOpen = true
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === statusItem?.menu else { return }
        isStatusMenuOpen = false
        if pendingMenuUpdate {
            pendingMenuUpdate = false
            DispatchQueue.main.async { [weak self] in
                self?.updateMenu()
            }
        }
    }

    private func bindMenuTargets(_ menu: NSMenu) {
        for item in menu.items {
            if item.action != nil && item.target == nil {
                item.target = self
            }
            if let sub = item.submenu {
                bindMenuTargets(sub)
            }
        }
    }

    @MainActor
    @objc func openControlCenter() {
        if isOnboardingRequired {
            openOnboardingGuide(initialStep: .welcome)
            return
        }
        if controlCenterController == nil {
            let controller = ControlCenterWindowController(appDelegate: self)
            controller.onVisibilityChanged = { [weak self] in
                self?.updateActivationPolicy()
            }
            controlCenterController = controller
        }
        controlCenterController?.present()
    }

    @MainActor
    func openOnboardingGuide(initialStep: OnboardingStep = .welcome) {
        closeStraySettingsWindows()
        if isOnboardingRequired {
            controlCenterController?.window?.orderOut(nil)
        }
        if onboardingController == nil {
            let controller = OnboardingWindowController(
                appDelegate: self,
                initialStep: initialStep
            )
            controller.onVisibilityChanged = { [weak self] in
                self?.updateActivationPolicy()
            }
            onboardingController = controller
        }
        onboardingController?.present(initialStep: initialStep)
    }

    /// Closes any empty SwiftUI Settings scene window macOS may surface on launch.
    @MainActor
    private func closeStraySettingsWindows() {
        for window in NSApp.windows {
            let isOwned = window === onboardingController?.window
                || window === controlCenterController?.window
                || CastViewerRegistry.shared.primaryVisibleWindow === window
            if !isOwned && window.title.localizedCaseInsensitiveContains("Settings") {
                window.orderOut(nil)
            }
        }
    }

    var isIncomingRequestsPaused: Bool { incomingRequestsPaused }

    func setIncomingRequestsPausedFromUI(_ paused: Bool) {
        incomingRequestsPaused = paused
        networkServer?.setIncomingPaused(paused)
        updateMenu()
    }

    func setQualityPresetFromUI(_ preset: QualityPreset) {
        qualityPreset = preset
        preset.persist()
        updateMenu()
        DuetooLog.log(
            "Quality preset → \(preset.rawValue) (applies on next stream start)"
        )
    }

    func applyDisplayModeFromUI(deviceId: Data, mode: DisplayMode) {
        Task { @MainActor in
            self.applyDisplayMode(deviceId: deviceId, mode: mode)
        }
    }

    func startStreamingFromUI() { startStreamingMatched() }
    func stopStreamingFromUI() { stopStreaming() }

    @MainActor
    func startStreamingFromUI(for deviceId: Data) {
        networkServer?.stopReverseCast(for: deviceId)
        if !isStreaming {
            guard HostSupport.checkPermissions() else {
                HostSupport.showPermissionAlert()
                return
            }
            let plan = networkServer?.hello(for: deviceId).map(planForHello) ?? currentPlan()
            sessionGeneration += 1
            ensurePipelineHub()
            _ = lifecycle.handle(.startRequested)
            isStreaming = true
            streamingPlan = plan
            updateMenu()
            DuetooLog.log(
                "Streaming armed for device: \(plan.logicalWidth)x\(plan.logicalHeight) @ \(plan.scale)x"
            )
        }
        if pipelineHub?.sourceId(for: deviceId) == nil,
           let hello = networkServer?.hello(for: deviceId) {
            bindReadyReceiver(deviceId: deviceId, hello: hello)
        }
    }

    func stopStreamingFromUI(for deviceId: Data) {
        guard isStreaming else { return }
        if pipelineHub?.sourceId(for: deviceId) != nil {
            pipelineHub?.release(deviceId: deviceId)
            if (pipelineHub?.binder.readyReceiverCount ?? 0) == 0 {
                stopDisplayPipelineKeepingConnections()
            } else {
                streamingPlan = pipelineHub?.binder.mirrorCoveringPlan() ?? streamingPlan
                updateMenu()
            }
        } else if (pipelineHub?.binder.readyReceiverCount ?? 0) == 0 {
            stopDisplayPipelineKeepingConnections()
        }
    }

    /// Stops capture and removes virtual displays while keeping all TCP companion
    /// sessions (Reverse Cast, Clipboard, File Drop, Notifications) alive.
    private func stopDisplayPipelineKeepingConnections() {
        let capture = screenCaptureManager
        screenCaptureManager = nil
        isStreaming = false
        streamingPlan = nil
        networkServer?.onTouchEvent = nil
        updateMenu()
        Task { @MainActor in
            await pipelineHub?.stopAll()
            pipelineHub = nil
            await capture?.stopCapture()
            virtualDisplayManager?.removeAllDisplays()
            DuetooLog.log("Display stream stopped (companion session kept alive)")
        }
    }
    func pairNewDeviceFromUI() { pairNewDevice() }
    func showQRCodeFromUI() { showQRCode() }
    func showAboutFromUI() { showAbout() }
    func quitFromUI() { quit() }
    func toggleLatencyProbeFromUI() { toggleLatencyProbe() }

    func performDeviceActionFromUI(deviceId: Data, action: DeviceRowAction) {
        let item = NSMenuItem()
        item.representedObject = DeviceMenuCommand(
            deviceId: deviceId,
            action: action
        )
        deviceMenuAction(item)
    }

    @objc private func showFileDrop() {
        guard let server = networkServer else { return }
        if fileDropPanel == nil {
            fileDropPanel = FileDropPanelController(server: server) { [weak self] deviceId, urls in
                self?.networkServer?.offerFileURLs(urls, toDeviceId: deviceId)
            }
        }
        fileDropPanel?.refresh()
        fileDropPanel?.showWindow(nil)
        fileDropPanel?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        trustChanges.register(trustLogObserver, name: "log")
        let server = NetworkServer(
            port: 7100,
            policy: pairingPolicy,
            incomingPolicy: incomingPolicy,
            denylist: deviceDenylist,
            trustChanges: trustChanges
        )
        wireNetworkServer(server)
        server.start()
        networkServer = server
    }

    // swiftlint:disable:next function_body_length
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
        server.onFileOfferPrompt = { [weak self] label, names, count, total, risky, respond in
            DispatchQueue.main.async {
                self?.presentIncomingFilePrompt(
                    deviceLabel: label,
                    names: names,
                    fileCount: count,
                    totalSize: total,
                    risky: risky,
                    respond: respond
                )
            }
        }
        server.onFileOfferCancelled = { [weak self] in
            self?.incomingFilePrompt?.markResolved()
            self?.incomingFilePrompt?.close()
            self?.incomingFilePrompt = nil
        }
        server.onAutoStart = { [weak self] trigger, startStreaming in
            self?.pendingStartStreamingImmediately = startStreaming
            self?.maybeAutoStart(trigger: trigger)
        }
        server.onReverseCastStarted = { [weak self] deviceId in
            self?.stopStreamingFromUI(for: deviceId)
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
                    self.networkServer?.stopReverseCast(for: deviceId)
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

    private static let autoStartDisplayKey = "duetoo.autoStartDisplayOnConnect"

    var autoStartDisplayOnConnect: Bool {
        get { UserDefaults.standard.bool(forKey: Self.autoStartDisplayKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoStartDisplayKey) }
    }

    private var pendingStartStreamingImmediately = false

    private func maybeAutoStart(trigger: AutoStartTrigger) {
        let allowStart: Bool
        switch trigger {
        case .trustedReconnect:
            allowStart = autoStartDisplayOnConnect
        case .codeOrQrApproved:
            allowStart = autoStartDisplayOnConnect && pendingStartStreamingImmediately
        case .unapproved:
            allowStart = false
        }
        let decision = AutoStartPolicy.decide(
            trigger: trigger,
            startStreamingImmediately: allowStart,
            isStreaming: isStreaming
        )
        guard decision == .start else {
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
            guard let self else { return }
            let displayID: CGDirectDisplayID
            if let deviceId,
               let id = self.pipelineHub?.displayID(for: deviceId) {
                displayID = id
            } else if let id = self.virtualDisplayManager?.displayID {
                displayID = id
            } else {
                return
            }
            self.touchInjector?.injectTouch(event, displayID: displayID)
        }
        wirePenStylusInput()
    }

    private func wirePenStylusInput() {
        networkServer?.onPenEvent = { [weak self] event, deviceId in
            guard let self else { return }
            let displayID = self.pipelineHub?.displayID(for: deviceId)
                ?? self.virtualDisplayManager?.displayID
            guard let displayID else { return }
            self.penStylusInjector.inject(event, deviceId: deviceId, displayID: displayID)
        }
        networkServer?.onPenRelease = { [weak self] deviceId in
            self?.penStylusInjector.releaseIfActive(for: deviceId)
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
        networkServer?.stopReverseCast(for: deviceId)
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
            startStreaming: autoStartDisplayOnConnect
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
        incomingPrompt?.markResolved()
        incomingPrompt?.close()
        incomingPrompt = nil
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

    private func presentIncomingPrompt(_ request: IncomingPromptRequest) {
        incomingPrompt?.markResolved()
        incomingPrompt?.close()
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

    // swiftlint:disable:next function_parameter_count
    private func presentIncomingFilePrompt(
        deviceLabel: String,
        names: [String],
        fileCount: Int,
        totalSize: UInt64,
        risky: Bool,
        respond: @escaping (ConsentDecision) -> Void
    ) {
        incomingFilePrompt?.markResolved()
        incomingFilePrompt?.close()
        let panel = IncomingFilePromptController(
            deviceLabel: deviceLabel,
            names: names,
            fileCount: fileCount,
            totalSize: totalSize,
            risky: risky,
            onAccept: { [weak self] in
                UserDefaults.standard.set(
                    true,
                    forKey: "duetoo.files.downloadsHintShown"
                )
                respond(.accept)
                self?.incomingFilePrompt = nil
            },
            onDecline: { [weak self] in
                respond(.decline)
                self?.incomingFilePrompt = nil
            }
        )
        incomingFilePrompt = panel
        panel.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Explicit lab opt-in only: `defaults write com.dutoo.dutoo duetoo.debugAutoAcceptIncoming -bool YES`
    /// or launch with `DUETOO_DEBUG_AUTO_ACCEPT=1`. Off by default.
    private static var debugAutoAcceptIncomingEnabled: Bool {
        if ProcessInfo.processInfo.environment["DUETOO_DEBUG_AUTO_ACCEPT"] == "1" {
            return true
        }
        return UserDefaults.standard.bool(forKey: "duetoo.debugAutoAcceptIncoming")
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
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
        case .setClipboardMode(let mode):
            networkServer?.setClipboardMode(deviceId: command.deviceId, mode: mode)
        case .setNotificationsOn:
            networkServer?.setNotificationsEnabled(
                true,
                deviceId: command.deviceId
            )
        case .setNotificationsOff:
            networkServer?.setNotificationsEnabled(
                false,
                deviceId: command.deviceId
            )
        case .setNotificationPreview(let mode):
            networkServer?.setNotificationPreview(
                mode,
                deviceId: command.deviceId
            )
        case .showMutedApps:
            break
        case .setFilesOn:
            networkServer?.setFilesEnabled(true, deviceId: command.deviceId)
        case .setFilesOff:
            networkServer?.setFilesEnabled(false, deviceId: command.deviceId)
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
        DispatchQueue.main.async { [weak self] in
            self?.updateMenu()
        }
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
        teardownTask = Task { @MainActor in
            await self.applyEffects(
                teardown,
                restartListener: restart && !allowExit,
                generation: generation
            )
        }
    }

    @MainActor
    private func applyEffects(
        _ effects: [StreamLifecycle.Effect],
        restartListener: Bool,
        generation: Int
    ) async {
        for effect in effects {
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
        await pipelineHub?.stopAll()
        pipelineHub = nil
        await capture?.stopCapture()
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
