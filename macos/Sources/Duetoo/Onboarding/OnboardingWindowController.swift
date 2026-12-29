import AppKit
import DuetooCore
import SwiftUI

@MainActor
final class OnboardingViewModel: ObservableObject {
    @Published var model: OnboardingFlowModel
    private weak var appDelegate: AppDelegate?
    private var pollTimer: Timer?
    var onDismiss: (() -> Void)?

    init(appDelegate: AppDelegate?, initialStep: OnboardingStep = .welcome) {
        self.appDelegate = appDelegate
        let initialPermissions = Self.currentPermissionSnapshot()
        self.model = OnboardingFlowModel(
            step: initialStep,
            permissions: initialPermissions
        )
    }

    static func currentPermissionSnapshot() -> OnboardingPermissionSnapshot {
        let screenRecording = CGPreflightScreenCaptureAccess()
        let options: NSDictionary = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false
        ]
        let accessibility = AXIsProcessTrustedWithOptions(options)
        return OnboardingPermissionSnapshot(
            screenRecording: screenRecording,
            accessibility: accessibility
        )
    }

    func startPollingIfNeeded() {
        refreshPermissionsNow()
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollTick()
            }
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func pollTick() {
        switch model.step {
        case .permissions:
            refreshPermissionsNow()
        case .pairing:
            refreshPairedDeviceStatus()
        default:
            break
        }
    }

    func refreshPermissionsNow() {
        let snapshot = Self.currentPermissionSnapshot()
        guard snapshot != model.permissions else { return }
        withAnimation(.easeInOut(duration: 0.25)) {
            _ = model.updatePermissions(snapshot)
        }
    }

    private func refreshPairedDeviceStatus() {
        guard model.step == .pairing, model.pairedDeviceName == nil else { return }
        if let connected = appDelegate?.networkServer?.deviceRows().first(where: { $0.status == .connected }) {
            withAnimation(.easeInOut(duration: 0.25)) {
                model.markDevicePaired(name: connected.name)
            }
        }
    }

    func openSystemSettings(for kind: OnboardingPermissionKind) {
        if kind == .screenRecording {
            _ = CGRequestScreenCaptureAccess()
        } else {
            let options: NSDictionary = [
                kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
            ]
            _ = AXIsProcessTrustedWithOptions(options)
        }
        if let url = URL(string: kind.settingsURLString) {
            NSWorkspace.shared.open(url)
        }
    }

    func openPairingPanel() {
        appDelegate?.pairNewDeviceFromUI()
    }

    func markCompleted() {
        UserDefaults.standard.set(
            true,
            forKey: OnboardingPersistencePolicy.completedUserDefaultsKey
        )
    }

    func finishAndOpenControlCenter() {
        markCompleted()
        stopPolling()
        onDismiss?()
        appDelegate?.openControlCenter()
    }

    func dismissForLater() {
        markCompleted()
        stopPolling()
        onDismiss?()
    }
}

/// Spec 047 — Native macOS window hosting the 5-step branded Onboarding Wizard.
@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    let viewModel: OnboardingViewModel
    var onVisibilityChanged: (() -> Void)?

    init(appDelegate: AppDelegate, initialStep: OnboardingStep = .welcome) {
        self.viewModel = OnboardingViewModel(
            appDelegate: appDelegate,
            initialStep: initialStep
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
            styleMask: [
                .titled,
                .closable,
                .fullSizeContentView
            ],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Duetoo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(
            srgbRed: 16.0 / 255.0,
            green: 17.0 / 255.0,
            blue: 20.0 / 255.0,
            alpha: 1.0
        )
        window.isReleasedWhenClosed = false
        window.center()

        let rootView = OnboardingView(viewModel: viewModel)
        window.contentViewController = NSHostingController(rootView: rootView)

        super.init(window: window)
        window.delegate = self
        viewModel.onDismiss = { [weak self] in
            self?.hideWindow()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(initialStep: OnboardingStep = .welcome) {
        viewModel.model.goTo(initialStep)
        viewModel.startPollingIfNeeded()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        onVisibilityChanged?()
        NSApp.activate(ignoringOtherApps: true)
    }

    func hideWindow() {
        viewModel.stopPolling()
        window?.orderOut(nil)
        onVisibilityChanged?()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        viewModel.markCompleted()
        viewModel.stopPolling()
        sender.orderOut(nil)
        onVisibilityChanged?()
        return false
    }
}
