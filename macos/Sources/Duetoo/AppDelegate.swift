import Cocoa
import SwiftUI
import VideoToolbox
import DuetooCore
import Darwin

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var virtualDisplayManager: VirtualDisplayManager?
    private var screenCaptureManager: ScreenCaptureManager?
    private var networkServer: NetworkServer?
    private var touchInjector: TouchInjector?

    private var isStreaming = false
    private var lastHello: HelloMessage?
    private var chosenProfile: ChosenProfile = .baseline(level: 31)
    private var lifecycle = StreamLifecycle()
    private var isTerminating = false
    private var signalSources: [DispatchSourceSignal] = []
    /// Serializes teardown so menu stop / disconnect / quit stay idempotent.
    private var teardownTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        virtualDisplayManager = VirtualDisplayManager()
        touchInjector = TouchInjector()
        installSignalHandlers()
        startNetworkServer()
        observeTestCommands()
        DuetooLog.log("Duetoo launched, listening on 7100")
    }

    func applicationShouldTerminate(
        _ sender: NSApplication
    ) -> NSApplication.TerminateReply {
        if isTerminating {
            return .terminateNow
        }
        isTerminating = true
        teardownTask?.cancel()
        let effects = lifecycle.handle(.hostTerminating)
        Task { @MainActor in
            await self.applyEffects(effects, restartListener: false)
            self.networkServer?.stop()
            self.networkServer = nil
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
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

    private func updateMenu() {
        statusItem?.menu = StatusMenuBuilder.build(
            isStreaming: isStreaming,
            plan: currentPlan(),
            actions: StatusMenuActions(
                stopStreaming: #selector(stopStreaming),
                startMatched: #selector(startStreamingMatched),
                startHiDPI: #selector(startStreamingHiDPI),
                showQRCode: #selector(showQRCode),
                showAbout: #selector(showAbout),
                quit: #selector(quit)
            )
        )
    }

    private func startNetworkServer() {
        let server = NetworkServer(port: 7100)
        wireNetworkServer(server)
        server.start()
        networkServer = server
    }

    private func wireNetworkServer(_ server: NetworkServer) {
        server.onNegotiated = { [weak self] hello, reply in
            DispatchQueue.main.async {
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
        }
        server.onReceiverReady = { [weak self] id in
            DispatchQueue.main.async {
                self?.routeLifecycle(.receiverReady(id))
            }
        }
        server.onReceiverDisconnected = { [weak self] id in
            DispatchQueue.main.async {
                self?.routeLifecycle(.receiverClosed(id))
            }
        }
    }

    private func installSignalHandlers() {
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        for sig in [SIGTERM, SIGINT] {
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.quit()
            }
            source.resume()
            signalSources.append(source)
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
        guard let displayID = virtualDisplayManager?.createDisplay(
            width: width,
            height: height,
            scale: scale
        ) else {
            HostSupport.showErrorAlert("Failed to create virtual display")
            return
        }

        screenCaptureManager = ScreenCaptureManager(
            displayID: displayID,
            profileLevel: chosenProfile.videoToolboxLevel,
            frameRate: 60
        )
        networkServer?.onTouchEvent = { [weak self] event in
            self?.touchInjector?.injectTouch(event, displayID: displayID)
        }
        screenCaptureManager?.onVideoFrame = { [weak self] data in
            self?.networkServer?.broadcast(videoData: data)
        }

        do {
            try screenCaptureManager?.startCapture()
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

    private func routeLifecycle(_ event: StreamLifecycle.Event) {
        let effects = lifecycle.handle(event)
        guard !effects.isEmpty else { return }
        let restart = effects.contains(.keepListening)
            && effects.contains(.closeReceiverSockets)
        let allowExit = effects.contains(.allowExit)
        teardownTask?.cancel()
        teardownTask = Task { @MainActor in
            await self.applyEffects(effects, restartListener: restart && !allowExit)
        }
    }

    @MainActor
    private func applyEffects(
        _ effects: [StreamLifecycle.Effect],
        restartListener: Bool
    ) async {
        for effect in effects {
            switch effect {
            case .stopCapture:
                await applyStopCapture()
            case .removeVirtualDisplay:
                applyRemoveVirtualDisplay()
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
    private func applyStopCapture() async {
        guard isStreaming || screenCaptureManager != nil else { return }
        let capture = screenCaptureManager
        screenCaptureManager = nil
        isStreaming = false
        updateMenu()
        await capture?.stopCapture()
        DuetooLog.log("Streaming stopped, display removed")
    }

    @MainActor
    private func applyRemoveVirtualDisplay() {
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
        let qrWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 350),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        qrWindow.title = "Connection QR Code"
        qrWindow.center()
        qrWindow.contentView = NSHostingView(
            rootView: QRCodeView(url: "duetoo://\(ip):7100")
        )
        qrWindow.makeKeyAndOrderFront(nil)
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Duetoo"
        alert.informativeText = """
        Open-source wireless second screen for your tablet.

        Turn your Huawei MatePad into a beautiful display for your Mac.

        Version 1.0.0
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc private func quit() {
        // Teardown runs in applicationShouldTerminate before exit.
        NSApplication.shared.terminate(nil)
    }
}
