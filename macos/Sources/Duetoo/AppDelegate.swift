import Cocoa
import VideoToolbox
import DuetooCore

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var virtualDisplayManager: VirtualDisplayManager?
    var screenCaptureManager: ScreenCaptureManager?
    private var networkServer: NetworkServer?
    private var touchInjector: TouchInjector?

    var isStreaming = false
    private var lastHello: HelloMessage?
    var chosenProfile: ChosenProfile = .baseline(level: 31)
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

    private var isTerminating: Bool { quitController.isTerminating }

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
        statusItem?.menu = StatusMenuBuilder.build(
            isStreaming: isStreaming,
            plan: currentPlan(),
            actions: StatusMenuActions(
                stopStreaming: #selector(stopStreaming),
                startMatched: #selector(startStreamingMatched),
                startHiDPI: #selector(startStreamingHiDPI),
                showQRCode: #selector(showQRCode),
                showAbout: #selector(showAbout),
                quit: #selector(quit),
                toggleLatencyProbe: #selector(toggleLatencyProbe)
            ),
            latencyProbeEnabled: latencyProbeEnabled
        )
    }

    private func startNetworkServer() {
        let server = NetworkServer(port: 7100)
        wireNetworkServer(server)
        server.start()
        networkServer = server
    }

    private func wireNetworkServer(_ server: NetworkServer) {
        // NetworkServer already hops callbacks to main.
        server.onNegotiated = { [weak self] hello, reply in
            guard let self = self else { return }
            if case .ack = reply {
                self.lastHello = hello
                self.chosenProfile = Handshake.choose(hello.profiles)
                self.updateMenu()
                DuetooLog.log(
                    "Handshake \(hello.widthPx)x\(hello.heightPx) " +
                    "profile \(self.chosenProfile.profile)"
                )
            } else {
                DuetooLog.log("Handshake rejected")
            }
        }
        server.onReceiverReady = { [weak self] id in
            self?.routeLifecycle(.receiverReady(id))
        }
        server.onReceiverDisconnected = { [weak self] id, reason in
            switch reason {
            case .timedOut:
                self?.routeLifecycle(.receiverTimedOut(id))
            case .closed:
                self?.routeLifecycle(.receiverClosed(id))
            }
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
        guard let hello = lastHello else { return .fallback }
        return DisplayPlan.matching(widthPx: hello.widthPx, heightPx: hello.heightPx)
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

        // Invalidate any in-flight auto-stop so it cannot remove this display.
        sessionGeneration += 1
        let generation = sessionGeneration

        guard let displayID = virtualDisplayManager?.createDisplay(
            width: width,
            height: height,
            scale: scale
        ) else {
            HostSupport.showErrorAlert("Failed to create virtual display")
            return
        }

        let capture = makeScreenCapture(displayID: displayID, generation: generation)
        screenCaptureManager = capture

        networkServer?.onTouchEvent = { [weak self] event in
            self?.touchInjector?.injectTouch(event, displayID: displayID)
        }
        capture.onVideoFrame = { [weak self] data in
            self?.networkServer?.broadcast(videoData: data)
        }

        do {
            try capture.startCapture()
            _ = lifecycle.handle(.startRequested)
            isStreaming = true
            updateMenu()
            DuetooLog.log(
                "Streaming started: \(width)x\(height) @ \(scale)x display=\(displayID)"
            )
        } catch {
            HostSupport.showErrorAlert("Failed to start capture: \(error)")
            virtualDisplayManager?.removeDisplay()
        }
    }

    @objc private func stopStreaming() {
        routeLifecycle(.stopRequested)
    }

    func routeLifecycle(_ event: StreamLifecycle.Event) {
        let effects = lifecycle.handle(event)
        guard !effects.isEmpty else { return }
        let restart = effects.contains(.keepListening)
            && effects.contains(.closeReceiverSockets)
        let allowExit = effects.contains(.allowExit)
        let generation = sessionGeneration
        teardownTask = Task { @MainActor in
            await self.applyEffects(
                effects,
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
            case .allowExit:
                break
            }
        }
    }

    @MainActor
    private func applyStopCapture(expectedGeneration: Int) async {
        guard expectedGeneration == sessionGeneration else { return }
        guard isStreaming || screenCaptureManager != nil else { return }
        let capture = screenCaptureManager
        screenCaptureManager = nil
        isStreaming = false
        updateMenu()
        await capture?.stopCapture()
        DuetooLog.log("Streaming stopped")
    }

    @MainActor
    private func applyRemoveVirtualDisplay(expectedGeneration: Int?) {
        if let expectedGeneration, expectedGeneration != sessionGeneration {
            return
        }
        virtualDisplayManager?.removeDisplay()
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
