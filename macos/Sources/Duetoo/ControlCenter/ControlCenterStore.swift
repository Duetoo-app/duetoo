import AppKit
import DuetooCore
import SwiftUI

struct QuickActionKey: Hashable {
    let deviceId: Data
    let feature: DeviceHubFeature
}

/// Bridges live AppDelegate / NetworkServer / DisplayPipelineHub state to SwiftUI.
@MainActor
final class ControlCenterStore: ObservableObject {
    @Published var selectedTab: ControlCenterTab = .displays
    @Published var selectedDeviceId: Data?
    @Published var isDevicesSidebarExpanded: Bool = true
    @Published private(set) var viewState: ControlCenterViewState
    @Published private(set) var deviceRows: [DeviceRow] = []
    @Published private(set) var isStreaming: Bool = false
    @Published private(set) var qualityPreset: QualityPreset = .balanced
    @Published private(set) var activeCodec: StreamCodec = .avc
    @Published private(set) var latencyProbeEnabled: Bool = false
    @Published var autoStartDisplayOnConnect: Bool = false
    @Published private(set) var clipboardPaused: Bool = false
    @Published private(set) var clipboardModes: [Data: ClipboardMode] = [:]
    @Published private(set) var notificationsEnabled: [Data: Bool] = [:]
    @Published private(set) var notificationPreviews: [Data: NotificationPreviewMode] = [:]
    @Published private(set) var pairingWindowRemaining: UInt64 = 0
    @Published private(set) var localIPAddress: String?
    @Published private(set) var fileDropTargets: [FileDropTargetRow] = []
    @Published private(set) var transferRows: [TransferListRow] = []
    @Published var fileDropStatusMessage: String = ""
    @Published private(set) var telemetryByDevice: [Data: DeviceTelemetry] = [:]
    @Published private(set) var latencyMsByDevice: [Data: Int] = [:]
    @Published private(set) var inferredFormFactorByDevice: [Data: DeviceFormFactor] = [:]
    @Published private(set) var helloDimensionsByDevice: [Data: (width: Int, height: Int)] = [:]
    @Published private(set) var previewImagesByDevice: [Data: NSImage] = [:]
    @Published private(set) var isReverseCastingByDevice: [Data: Bool] = [:]
    @Published var quickActionStates: [QuickActionKey: FeatureLaunchState] = [:]
    @Published private(set) var wakeCoordinator = WakeReconnectCoordinator()

    weak var appDelegate: AppDelegate?
    private var refreshTimer: Timer?
    private var screenParamsObserver: NSObjectProtocol?
    private var isRefreshInFlight = false
    private var pendingRefresh = false
    var actionTimeouts: [QuickActionKey: Task<Void, Never>] = [:]
    static let permissionTimeoutSeconds: UInt64 = 20

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
        self.viewState = ControlCenterPresenter.present(
            Self.buildInput(appDelegate: appDelegate, selectedDeviceId: nil, snapshot: .empty)
        )
        bindDeviceHubCallbacks()
        refresh()
    }

    private func bindDeviceHubCallbacks() {
        guard let server = appDelegate?.networkServer else { return }
        server.onDeviceTelemetryChanged = { [weak self] deviceId, telemetry in
            Task { @MainActor in
                self?.telemetryByDevice[deviceId] = telemetry
            }
        }
        server.onFeatureStartStatus = { [weak self] deviceId, status in
            Task { @MainActor in
                self?.handleFeatureStartStatus(deviceId: deviceId, status: status)
            }
        }
    }

    func startLiveUpdates() {
        refresh()
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        if screenParamsObserver == nil {
            screenParamsObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
        }
    }

    func stopLiveUpdates() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let screenParamsObserver { NotificationCenter.default.removeObserver(screenParamsObserver) }
        screenParamsObserver = nil
    }

    func refresh() {
        guard let appDelegate else {
            isRefreshInFlight = false
            pendingRefresh = false
            return
        }
        if isRefreshInFlight {
            pendingRefresh = true
            return
        }
        guard let server = appDelegate.networkServer else {
            isRefreshInFlight = false
            pendingRefresh = false
            apply(snapshot: .empty, appDelegate: appDelegate)
            return
        }
        let extendCap = appDelegate.pipelineHub?.extendCapReached ?? false
        isRefreshInFlight = true
        pendingRefresh = false
        server.fetchHostSnapshot(extendCapReached: extendCap) { [weak self] snapshot in
            Task { @MainActor [weak self] in
                self?.finishRefresh(with: snapshot)
            }
        }
    }

    private func finishRefresh(with snapshot: HostSnapshot) {
        isRefreshInFlight = false
        if let appDelegate {
            apply(snapshot: snapshot, appDelegate: appDelegate)
        }
        if pendingRefresh {
            pendingRefresh = false
            refresh()
        }
    }

    private func apply(snapshot: HostSnapshot, appDelegate: AppDelegate) {
        let rows = snapshot.deviceRows
        deviceRows = rows
        isStreaming = appDelegate.isStreaming
        qualityPreset = appDelegate.qualityPreset
        activeCodec = appDelegate.streamCodec
        latencyProbeEnabled = appDelegate.latencyProbeEnabled
        autoStartDisplayOnConnect = appDelegate.autoStartDisplayOnConnect
        clipboardPaused = snapshot.isClipboardPaused
        pairingWindowRemaining = snapshot.pairingWindowRemaining
        localIPAddress = HostSupport.localIPAddress()
        fileDropTargets = snapshot.fileDropTargets
        transferRows = TransferListPresenter.rows(from: snapshot.transferSnapshots)

        clipboardModes = snapshot.clipboardModes
        notificationsEnabled = snapshot.notificationsEnabled
        notificationPreviews = snapshot.notificationPreviews
        latencyMsByDevice = snapshot.latencyMsByDevice
        var telemetryMap = telemetryByDevice
        var inferredMap = inferredFormFactorByDevice
        var helloDimsMap = helloDimensionsByDevice
        for row in rows {
            if row.status == .connected {
                wakeCoordinator.notifyDeviceConnected(row.deviceId)
            }
            if let telemetry = snapshot.telemetryByDevice[row.deviceId] {
                telemetryMap[row.deviceId] = telemetry
            }
            if let hello = snapshot.helloByDevice[row.deviceId] {
                inferredMap[row.deviceId] = Self.inferFormFactor(name: row.name, hello: hello)
                if hello.widthPx > 0, hello.heightPx > 0 {
                    helloDimsMap[row.deviceId] = (Int(hello.widthPx), Int(hello.heightPx))
                }
            } else if inferredMap[row.deviceId] == nil {
                inferredMap[row.deviceId] = Self.inferFormFactor(name: row.name, hello: nil)
            }
        }
        telemetryByDevice = telemetryMap
        inferredFormFactorByDevice = inferredMap
        helloDimensionsByDevice = helloDimsMap
        updatePreviewMaps(rows: rows, server: appDelegate.networkServer)

        let input = Self.buildInput(
            appDelegate: appDelegate,
            selectedDeviceId: selectedDeviceId,
            snapshot: snapshot
        )
        viewState = ControlCenterPresenter.present(input)
    }

    private func updatePreviewMaps(rows: [DeviceRow], server: NetworkServer?) {
        var previewMapImages = previewImagesByDevice
        var reverseCastMap: [Data: Bool] = [:]
        for row in rows {
            let casting = server?.isReverseCasting(deviceId: row.deviceId) ?? false
            reverseCastMap[row.deviceId] = casting
            if casting, let winNum = server?.reverseCastWindowNumber(for: row.deviceId) {
                DevicePreviewCache.shared.captureReverseCastWindow(
                    windowNumber: winNum,
                    for: row.deviceId
                )
            }
            let displayID = isStreaming ? appDelegate?.pipelineHub?.displayID(for: row.deviceId) : nil
            if let thumb = DevicePreviewCache.shared.thumbnail(
                for: row.deviceId,
                activeDisplayID: displayID,
                isReverseCasting: casting
            ) {
                previewMapImages[row.deviceId] = thumb
            }
        }
        previewImagesByDevice = previewMapImages
        isReverseCastingByDevice = reverseCastMap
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
        guard let deviceId = viewState.activeDeviceId else {
            if isStreaming { appDelegate?.stopStreamingFromUI() } else { appDelegate?.startStreamingFromUI() }
            refresh()
            return
        }
        if viewState.isActiveDeviceStreaming {
            appDelegate?.stopStreamingFromUI(for: deviceId)
        } else {
            appDelegate?.startStreamingFromUI(for: deviceId)
        }
        refresh()
    }

    func pairNewDevice() { appDelegate?.pairNewDeviceFromUI() }
    func showQRCode() { appDelegate?.showQRCodeFromUI() }
    func showAbout() { appDelegate?.showAboutFromUI() }
    func openOnboardingGuide() { appDelegate?.openOnboardingGuide(initialStep: .welcome) }
    func openPermissionsGuide() { appDelegate?.openOnboardingGuide(initialStep: .permissions) }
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
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            return
        }
        let folder = downloads.appendingPathComponent("Duetoo", isDirectory: true)
        let url = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else {
            NSWorkspace.shared.open(folder)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

extension ControlCenterStore {
    func moveDisplay(
        deviceId: Data,
        toOriginX originX: Int32,
        originY: Int32,
        placement: DisplayArrangementGeometry.SavedPlacement?
    ) {
        if let placement { SavedDisplayPlacementStore.save(placement, for: deviceId) }
        if let displayID = appDelegate?.pipelineHub?.displayID(for: deviceId) {
            _ = appDelegate?.virtualDisplayManager?.moveDisplay(
                displayID: displayID,
                originX: originX,
                originY: originY
            )
        }
        refresh()
    }

    func displayBounds(for deviceId: Data) -> DisplayArrangementGeometry.Rect? {
        guard let displayID = appDelegate?.pipelineHub?.displayID(for: deviceId), displayID != 0 else { return nil }
        let bounds = CGDisplayBounds(displayID)
        return DisplayArrangementGeometry.Rect(
            x: Double(bounds.origin.x),
            y: Double(bounds.origin.y),
            width: Double(bounds.size.width),
            height: Double(bounds.size.height)
        )
    }

    func physicalAnchors() -> [DisplayArrangementGeometry.Anchor] {
        NSScreen.screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let displayID = CGDirectDisplayID(num.uint32Value)
            let isVirtual = DisplayIdentityPolicy.isDuetooVirtual(
                vendorID: CGDisplayVendorNumber(displayID),
                productID: CGDisplayModelNumber(displayID)
            )
            if isVirtual { return nil }
            let bounds = CGDisplayBounds(displayID)
            return DisplayArrangementGeometry.Anchor(
                id: displayID,
                rect: DisplayArrangementGeometry.Rect(
                    x: Double(bounds.origin.x),
                    y: Double(bounds.origin.y),
                    width: Double(bounds.size.width),
                    height: Double(bounds.size.height)
                )
            )
        }
    }

    static func buildInput(
        appDelegate: AppDelegate,
        selectedDeviceId: Data?,
        snapshot: HostSnapshot
    ) -> ControlCenterInput {
        let resolvedRows = snapshot.deviceRows
        var displaySpecs: [Data: DisplaySpec] = [:]
        var streamingDeviceIds: Set<Data> = []
        for row in resolvedRows where row.status == .connected {
            if let hello = snapshot.helloByDevice[row.deviceId],
               hello.widthPx > 0, hello.heightPx > 0 {
                let fps = appDelegate.qualityPreset.fps
                displaySpecs[row.deviceId] = DisplaySpec(
                    widthPx: Int(hello.widthPx),
                    heightPx: Int(hello.heightPx),
                    refreshHz: fps
                )
            }
            if appDelegate.isStreaming,
               appDelegate.pipelineHub?.sourceId(for: row.deviceId) != nil {
                streamingDeviceIds.insert(row.deviceId)
            }
        }
        let activeConnectedId = resolvedRows
            .first(where: { $0.status == .connected && $0.deviceId == selectedDeviceId })?.deviceId
            ?? resolvedRows.first(where: { $0.status == .connected })?.deviceId
        let activeLatency = activeConnectedId.flatMap { snapshot.latencyMsByDevice[$0] }
        let physical = currentPhysicalDisplays()
        return ControlCenterInput(
            hostName: Host.current().localizedName ?? "Mac",
            hostResolution: physical.host,
            externalDisplays: physical.externals,
            deviceRows: resolvedRows,
            selectedDeviceId: selectedDeviceId,
            activeDisplaySpecs: displaySpecs,
            isStreaming: appDelegate.isStreaming,
            streamingDeviceIds: streamingDeviceIds,
            qualityPreset: appDelegate.qualityPreset,
            activeCodec: appDelegate.streamCodec,
            latencyProbeEnabled: appDelegate.latencyProbeEnabled,
            measuredLatencyMs: activeLatency,
            clipboardModeByDevice: snapshot.clipboardModes,
            notificationsEnabledByDevice: snapshot.notificationsEnabled,
            incomingRequestsPaused: appDelegate.isIncomingRequestsPaused
        )
    }

    private static func currentPhysicalDisplays() -> (
        host: DisplaySpec,
        externals: [PhysicalExternalDisplay]
    ) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            return (DisplaySpec(widthPx: 2560, heightPx: 1600, refreshHz: 60), [])
        }

        var physicalItems: [PhysicalExternalDisplay] = []
        for screen in screens {
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let displayID = CGDirectDisplayID(num.uint32Value)
            let vendor = CGDisplayVendorNumber(displayID)
            let product = CGDisplayModelNumber(displayID)
            if DisplayIdentityPolicy.isDuetooVirtual(vendorID: vendor, productID: product) {
                continue
            }
            let spec = displaySpec(for: screen, displayID: displayID)
            let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
            physicalItems.append(
                PhysicalExternalDisplay(
                    id: displayID,
                    name: screen.localizedName.isEmpty ? "External Display" : screen.localizedName,
                    resolution: spec,
                    isBuiltIn: isBuiltIn
                )
            )
        }

        guard !physicalItems.isEmpty else {
            return (fallbackHostDisplaySpec(), [])
        }

        if let hostIndex = physicalItems.firstIndex(where: \.isBuiltIn) {
            let host = physicalItems.remove(at: hostIndex)
            return (host.resolution, physicalItems)
        }
        let mainID = CGMainDisplayID()
        if let mainIndex = physicalItems.firstIndex(where: { $0.id == mainID }) {
            let host = physicalItems.remove(at: mainIndex)
            return (host.resolution, physicalItems)
        }
        let host = physicalItems.removeFirst()
        return (host.resolution, physicalItems)
    }

    private static func displaySpec(for screen: NSScreen, displayID: CGDirectDisplayID) -> DisplaySpec {
        let mode = CGDisplayCopyDisplayMode(displayID)
        let widthPx: Int
        let heightPx: Int
        if let mode, mode.pixelWidth > 0, mode.pixelHeight > 0 {
            widthPx = mode.pixelWidth
            heightPx = mode.pixelHeight
        } else {
            let scale = screen.backingScaleFactor
            widthPx = Int((screen.frame.width * scale).rounded())
            heightPx = Int((screen.frame.height * scale).rounded())
        }
        let refreshHz: Int
        if let mode, mode.refreshRate > 0 {
            refreshHz = Int(mode.refreshRate.rounded())
        } else {
            refreshHz = max(screen.maximumFramesPerSecond, 60)
        }
        return DisplaySpec(widthPx: widthPx, heightPx: heightPx, refreshHz: refreshHz)
    }

    private static func fallbackHostDisplaySpec() -> DisplaySpec {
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
