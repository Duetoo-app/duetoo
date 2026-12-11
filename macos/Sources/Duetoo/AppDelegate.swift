import Cocoa
import SwiftUI
import VideoToolbox
import DuetooCore

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var virtualDisplayManager: VirtualDisplayManager?
    private var screenCaptureManager: ScreenCaptureManager?
    private var networkServer: NetworkServer?
    private var touchInjector: TouchInjector?
    
    private var isStreaming = false
    private var lastHello: HelloMessage?
    private var chosenProfile: ChosenProfile = .baseline(level: 31)
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()
        setupManagers()
        
        // Start network server immediately (includes Bonjour advertising)
        networkServer = NetworkServer(port: 7100)
        networkServer?.onNegotiated = { [weak self] hello, reply in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if case .ack = reply {
                    self.lastHello = hello
                    self.chosenProfile = Handshake.choose(hello.profiles)
                    self.updateMenu()
                    DuetooLog.log("Handshake \(hello.widthPx)x\(hello.heightPx) profile \(self.chosenProfile.profile)")
                } else {
                    DuetooLog.log("Handshake rejected")
                }
            }
        }
        networkServer?.start()
        observeTestCommands()
        DuetooLog.log("Duetoo launched, listening on 7100")
    }
    
    /// Lets a local test post `com.dutoo.startStreaming` / `com.dutoo.stopStreaming`
    /// without clicking the menu bar. Delivered only on this Mac.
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
            let image = Self.loadMenuBarTemplate()
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Duetoo"
        }
        
        updateMenu()
    }
    
    private func updateMenu() {
        let menu = NSMenu()
        
        if isStreaming {
            menu.addItem(
                NSMenuItem(
                    title: "Stop Streaming",
                    action: #selector(stopStreaming),
                    keyEquivalent: ""
                )
            )
            
            if let ip = getLocalIPAddress() {
                let ipItem = NSMenuItem(
                    title: "IP: \(ip):7100",
                    action: nil,
                    keyEquivalent: ""
                )
                ipItem.isEnabled = false
                menu.addItem(ipItem)
            }
            
            menu.addItem(
                NSMenuItem(
                    title: "Show QR Code",
                    action: #selector(showQRCode),
                    keyEquivalent: ""
                )
            )
        } else {
            let plan = currentPlan()
            menu.addItem(
                NSMenuItem(
                    title: "Start Streaming (\(plan.pixelWidth)x\(plan.pixelHeight))",
                    action: #selector(startStreamingMatched),
                    keyEquivalent: ""
                )
            )
            
            menu.addItem(
                NSMenuItem(
                    title: "Start Streaming (1280x800 HiDPI)",
                    action: #selector(startStreamingHiDPI),
                    keyEquivalent: ""
                )
            )
        }
        
        menu.addItem(NSMenuItem.separator())
        
        menu.addItem(
            NSMenuItem(
                title: "About",
                action: #selector(showAbout),
                keyEquivalent: ""
            )
        )
        
        menu.addItem(
            NSMenuItem(
                title: "Quit",
                action: #selector(quit),
                keyEquivalent: "q"
            )
        )
        
        statusItem?.menu = menu
    }
    
    private func setupManagers() {
        virtualDisplayManager = VirtualDisplayManager()
        touchInjector = TouchInjector()
    }
    
    @objc private func startStreamingMatched() {
        let plan = currentPlan()
        startStreaming(width: plan.logicalWidth, height: plan.logicalHeight, scale: plan.scale)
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
        
        // Check permissions
        guard checkPermissions() else {
            showPermissionAlert()
            return
        }
        
        // Create virtual display
        guard let displayID = virtualDisplayManager?.createDisplay(
            width: width,
            height: height,
            scale: scale
        ) else {
            showErrorAlert("Failed to create virtual display")
            return
        }
        
        // Setup screen capture with the profile the tablet said it can decode.
        screenCaptureManager = ScreenCaptureManager(
            displayID: displayID,
            profileLevel: chosenProfile.videoToolboxLevel,
            frameRate: 60
        )
        
        // Set up touch injection callback on existing network server
        networkServer?.onTouchEvent = { [weak self] event in
            self?.touchInjector?.injectTouch(event, displayID: displayID)
        }
        
        // Connect capture to network
        screenCaptureManager?.onVideoFrame = { [weak self] data in
            self?.networkServer?.broadcast(videoData: data)
        }
        
        // Discovery service already started at launch
        
        // Start capture
        do {
            try screenCaptureManager?.startCapture()
            // Network server already running from launch
            
            isStreaming = true
            updateMenu()
            
            DuetooLog.log("Streaming started: \(width)x\(height) @ \(scale)x display=\(displayID)")
        } catch {
            showErrorAlert("Failed to start capture: \(error)")
            virtualDisplayManager?.removeDisplay()
        }
    }
    
    @objc private func stopStreaming() {
        let capture = screenCaptureManager
        screenCaptureManager = nil
        isStreaming = false
        updateMenu()
        
        Task { @MainActor in
            await capture?.stopCapture()
            self.virtualDisplayManager?.removeDisplay()
            self.networkServer?.onTouchEvent = nil
            // Drop the tablet socket so its reader exits and the activity closes.
            self.networkServer?.stop()
            try? await Task.sleep(nanoseconds: 400_000_000)
            self.networkServer = NetworkServer(port: 7100)
            self.networkServer?.start()
            DuetooLog.log("Streaming stopped, display removed, connections closed")
        }
    }
    
    @objc private func showQRCode() {
        guard let ip = getLocalIPAddress() else { return }
        
        let qrWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 350),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        qrWindow.title = "Connection QR Code"
        qrWindow.center()
        
        let hostView = NSHostingView(
            rootView: QRCodeView(url: "duetoo://\(ip):7100")
        )
        qrWindow.contentView = hostView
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
        stopStreaming()
        networkServer?.stop()
        NSApplication.shared.terminate(nil)
    }
    

    private static func loadMenuBarTemplate() -> NSImage? {
        if let image = NSImage(named: "MenuBarMarkTemplate") {
            return image
        }
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(
            forResource: "MenuBarMarkTemplate",
            withExtension: "png"
        ), let image = NSImage(contentsOf: url) {
            return image
        }
        #endif
        if let url = Bundle.main.url(
            forResource: "MenuBarMarkTemplate",
            withExtension: "png"
        ), let image = NSImage(contentsOf: url) {
            return image
        }
        return nil
    }

    private func checkPermissions() -> Bool {
        // Check Screen Recording permission
        guard CGPreflightScreenCaptureAccess() else {
            return false
        }
        
        // Check Accessibility permission
        let options: NSDictionary = [
            kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: false
        ]
        guard AXIsProcessTrustedWithOptions(options) else {
            return false
        }
        
        return true
    }
    
    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Permissions Required"
        alert.informativeText = """
        This app requires the following permissions:
        
        1. Screen Recording - to capture the virtual display
        2. Accessibility - to inject touch events
        
        Please grant these permissions in System Settings > Privacy & Security.
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!
            )
        }
    }
    
    private func showErrorAlert(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Error"
        alert.informativeText = message
        alert.alertStyle = .critical
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    private func getLocalIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        
        guard getifaddrs(&ifaddr) == 0 else { return nil }
        defer { freeifaddrs(ifaddr) }
        
        var ptr = ifaddr
        while ptr != nil {
            defer { ptr = ptr?.pointee.ifa_next }
            
            guard let interface = ptr?.pointee else { continue }
            let addrFamily = interface.ifa_addr.pointee.sa_family
            
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    address = String(cString: hostname)
                    break
                }
            }
        }
        
        return address
    }
}

struct QRCodeView: View {
    let url: String
    
    var body: some View {
        VStack(spacing: 20) {
            if let qrImage = generateQRCode(from: url) {
                Image(nsImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 250, height: 250)
            }
            
            Text(url)
                .font(.caption)
                .foregroundColor(.secondary)
                .textSelection(.enabled)
        }
        .padding()
    }
    
    private func generateQRCode(from string: String) -> NSImage? {
        let data = string.data(using: .utf8)
        
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")
        
        guard let ciImage = filter.outputImage else { return nil }
        
        let transform = CGAffineTransform(scaleX: 10, y: 10)
        let scaledImage = ciImage.transformed(by: transform)
        
        let rep = NSCIImageRep(ciImage: scaledImage)
        let nsImage = NSImage(size: rep.size)
        nsImage.addRepresentation(rep)
        
        return nsImage
    }
}
