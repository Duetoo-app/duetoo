import AppKit
import DuetooCore
import SwiftUI

/// Bridges live AppDelegate / NetworkServer / DisplayPipelineHub state to SwiftUI.
@MainActor
final class ControlCenterStore: ObservableObject {
    @Published var selectedTab: ControlCenterTab = .displays
    @Published var selectedDeviceId: Data?
    @Published private(set) var viewState: ControlCenterViewState
    @Published private(set) var deviceRows: [DeviceRow] = []
    @Published private(set) var isStreaming: Bool = false
    @Published private(set) var qualityPreset: QualityPreset = .balanced
    @Published private(set) var activeCodec: StreamCodec = .avc
    @Published private(set) var latencyProbeEnabled: Bool = false
    @Published private(set) var clipboardPaused: Bool = false
    @Published private(set) var clipboardModes: [Data: ClipboardMode] = [:]
    @Published private(set) var notificationsEnabled: [Data: Bool] = [:]
    @Published private(set) var notificationPreviews: [Data: NotificationPreviewMode] = [:]
    @Published private(set) var pairingWindowRemaining: UInt64 = 0
    @Published private(set) var localIPAddress: String?
    @Published private(set) var fileDropTargets: [FileDropTargetRow] = []
    @Published private(set) var transferRows: [TransferListRow] = []
    @Published var fileDropStatusMessage: String = ""

    private weak var appDelegate: AppDelegate?
    private var refreshTimer: Timer?

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        self.viewState = ControlCenterPresenter.present(
            Self.buildInput(appDelegate: appDelegate, selectedDeviceId: nil)
        )
        refresh()
    }

    func startLiveUpdates() {
        refresh()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func stopLiveUpdates() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func refresh() {
        guard let appDelegate else { return }
        let server = appDelegate.networkServer
        let rows = server?.deviceRows() ?? []
        deviceRows = rows
        isStreaming = appDelegate.isStreaming
        qualityPreset = appDelegate.qualityPreset
        activeCodec = appDelegate.streamCodec
        latencyProbeEnabled = appDelegate.latencyProbeEnabled
        clipboardPaused = server?.isClipboardPaused() ?? false
        pairingWindowRemaining = server?.pairingWindowRemainingSeconds() ?? 0
        localIPAddress = HostSupport.localIPAddress()
        fileDropTargets = server?.fileDropTargets() ?? []
        transferRows = TransferListPresenter.rows(from: server?.transferSnapshots() ?? [])

        var clipMap: [Data: ClipboardMode] = [:]
        var notifMap: [Data: Bool] = [:]
        var previewMap: [Data: NotificationPreviewMode] = [:]
        for row in rows {
            clipMap[row.deviceId] = server?.clipboardMode(for: row.deviceId) ?? .off
            notifMap[row.deviceId] = server?.isNotificationsEnabled(for: row.deviceId) ?? false
            previewMap[row.deviceId] = server?.notificationPreviewMode(for: row.deviceId) ?? .always
        }
        clipboardModes = clipMap
        notificationsEnabled = notifMap
        notificationPreviews = previewMap

        let input = Self.buildInput(
            appDelegate: appDelegate,
            selectedDeviceId: selectedDeviceId,
            rows: rows,
            clipboardModes: clipMap,
            notificationsEnabled: notifMap
        )
        viewState = ControlCenterPresenter.present(input)
    }

    // MARK: - Actions bound to real controllers

    func setDisplayMode(_ mode: DisplayMode) {
        guard let deviceId = viewState.activeDeviceId else { return }
        appDelegate?.applyDisplayModeFromUI(deviceId: deviceId, mode: mode)
        refresh()
    }

    func setSharpnessHevc(_ enabled: Bool) {
        let preset: QualityPreset = enabled ? .sharp : .balanced
        appDelegate?.setQualityPresetFromUI(preset)
        refresh()
    }

    func setQualityPreset(_ preset: QualityPreset) {
        appDelegate?.setQualityPresetFromUI(preset)
        refresh()
    }

    func setSharedClipboard(_ enabled: Bool) {
        guard let deviceId = viewState.activeDeviceId else { return }
        let mode: ClipboardMode = enabled ? .both : .off
        appDelegate?.networkServer?.setClipboardMode(deviceId: deviceId, mode: mode)
        refresh()
    }

    func setClipboardMode(_ mode: ClipboardMode, for deviceId: Data) {
        appDelegate?.networkServer?.setClipboardMode(deviceId: deviceId, mode: mode)
        refresh()
    }

    func setClipboardPaused(_ paused: Bool) {
        appDelegate?.networkServer?.setClipboardPaused(paused)
        refresh()
    }

    func setFileDrop(_ enabled: Bool) {
        guard let deviceId = viewState.activeDeviceId else { return }
        appDelegate?.networkServer?.setFilesEnabled(enabled, deviceId: deviceId)
        refresh()
    }

    func setAndroidNotifications(_ enabled: Bool) {
        guard let deviceId = viewState.activeDeviceId else { return }
        appDelegate?.networkServer?.setNotificationsEnabled(enabled, deviceId: deviceId)
        refresh()
    }

    func setNotificationPreview(_ mode: NotificationPreviewMode, for deviceId: Data) {
        appDelegate?.networkServer?.setNotificationPreview(mode, deviceId: deviceId)
        refresh()
    }

    func setZeroTapAutoConnect(_ enabled: Bool) {
        appDelegate?.setIncomingRequestsPausedFromUI(!enabled)
        refresh()
    }

    func toggleLatencyProbe() {
        appDelegate?.toggleLatencyProbeFromUI()
        refresh()
    }

    func toggleStreaming() {
        if isStreaming {
            appDelegate?.stopStreamingFromUI()
        } else {
            appDelegate?.startStreamingFromUI()
        }
        refresh()
    }

    func pairNewDevice() { appDelegate?.pairNewDeviceFromUI() }
    func showQRCode() { appDelegate?.showQRCodeFromUI() }
    func showAbout() { appDelegate?.showAboutFromUI() }
    func quitApp() { appDelegate?.quitFromUI() }

    func performDeviceAction(_ action: DeviceRowAction, for deviceId: Data) {
        appDelegate?.performDeviceActionFromUI(deviceId: deviceId, action: action)
        refresh()
    }

    func offerFiles(_ urls: [URL], to deviceId: Data) {
        appDelegate?.networkServer?.offerFileURLs(urls, toDeviceId: deviceId)
        refresh()
    }

    func cancelTransfers() {
        appDelegate?.networkServer?.cancelFileTransfers(forDeviceId: nil)
        refresh()
    }

    func revealDownloadedFile(name: String) {
        guard let downloads = FileManager.default.urls(
            for: .downloadsDirectory,
            in: .userDomainMask
        ).first else { return }
        let folder = downloads.appendingPathComponent("Duetoo", isDirectory: true)
        let url = folder.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(folder)
        }
    }

    // MARK: - Snapshot Builder

    private static func buildInput(
        appDelegate: AppDelegate,
        selectedDeviceId: Data?,
        rows: [DeviceRow]? = nil,
        clipboardModes: [Data: ClipboardMode] = [:],
        notificationsEnabled: [Data: Bool] = [:]
    ) -> ControlCenterInput {
        let server = appDelegate.networkServer
        let resolvedRows = rows ?? server?.deviceRows() ?? []
        var displaySpecs: [Data: DisplaySpec] = [:]
        for row in resolvedRows where row.status == .connected {
            if let hello = server?.hello(for: row.deviceId),
               hello.widthPx > 0, hello.heightPx > 0 {
                let fps = appDelegate.qualityPreset.fps
                displaySpecs[row.deviceId] = DisplaySpec(
                    widthPx: Int(hello.widthPx),
                    heightPx: Int(hello.heightPx),
                    refreshHz: fps
                )
            }
        }
        return ControlCenterInput(
            hostName: Host.current().localizedName ?? "Mac",
            hostResolution: currentHostDisplaySpec(),
            deviceRows: resolvedRows,
            selectedDeviceId: selectedDeviceId,
            activeDisplaySpecs: displaySpecs,
            isStreaming: appDelegate.isStreaming,
            qualityPreset: appDelegate.qualityPreset,
            activeCodec: appDelegate.streamCodec,
            latencyProbeEnabled: appDelegate.latencyProbeEnabled,
            measuredLatencyMs: nil,
            clipboardModeByDevice: clipboardModes,
            notificationsEnabledByDevice: notificationsEnabled,
            incomingRequestsPaused: appDelegate.isIncomingRequestsPaused
        )
    }

    private static func currentHostDisplaySpec() -> DisplaySpec {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return DisplaySpec(widthPx: 2560, heightPx: 1600, refreshHz: 60)
        }
        let scale = screen.backingScaleFactor
        let widthPx = Int((screen.frame.width * scale).rounded())
        let heightPx = Int((screen.frame.height * scale).rounded())
        let refreshHz = max(screen.maximumFramesPerSecond, 60)
        return DisplaySpec(widthPx: widthPx, heightPx: heightPx, refreshHz: refreshHz)
    }
}
