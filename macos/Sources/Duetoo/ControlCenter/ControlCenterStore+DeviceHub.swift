import AppKit
import DuetooCore
import Foundation

extension ControlCenterStore {
    static func displaySpec(for screen: NSScreen, displayID: CGDirectDisplayID) -> DisplaySpec {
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

    static func fallbackHostDisplaySpec() -> DisplaySpec {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return DisplaySpec(widthPx: 2560, heightPx: 1600, refreshHz: 60)
        }
        let scale = screen.backingScaleFactor
        let widthPx = Int((screen.frame.width * scale).rounded())
        let heightPx = Int((screen.frame.height * scale).rounded())
        let refreshHz = max(screen.maximumFramesPerSecond, 60)
        return DisplaySpec(widthPx: widthPx, heightPx: heightPx, refreshHz: refreshHz)
    }

    func setAutoStartDisplayOnConnect(_ enabled: Bool) {
        appDelegate?.autoStartDisplayOnConnect = enabled
        autoStartDisplayOnConnect = enabled
    }

    func selectDevice(_ deviceId: Data, openDevicesTab: Bool = true) {
        selectedDeviceId = deviceId
        if openDevicesTab {
            selectedTab = .devices
        }
        refresh()
    }

    func formFactor(for row: DeviceRow) -> DeviceFormFactor {
        if let reported = telemetryByDevice[row.deviceId]?.formFactor,
           reported != .unknown {
            return reported
        }
        return inferredFormFactorByDevice[row.deviceId]
            ?? Self.inferFormFactor(name: row.name, hello: nil)
    }

    func bezelMetrics(for row: DeviceRow) -> DeviceBezelMetrics {
        let factor = formFactor(for: row)
        let telemetry = telemetryByDevice[row.deviceId]
        let widthPx: Int
        let heightPx: Int
        let orientation: DeviceOrientation
        if let telemetry, telemetry.screenWidthPx > 0, telemetry.screenHeightPx > 0 {
            widthPx = telemetry.screenWidthPx
            heightPx = telemetry.screenHeightPx
            orientation = telemetry.orientation
        } else if let helloDims = helloDimensionsByDevice[row.deviceId] {
            widthPx = helloDims.width
            heightPx = helloDims.height
            orientation = .unknown
        } else {
            widthPx = 0
            heightPx = 0
            orientation = .unknown
        }
        return DeviceBezelMetrics.compute(
            formFactor: factor,
            screenWidthPx: widthPx,
            screenHeightPx: heightPx,
            orientation: orientation
        )
    }

    func isPreviewLive(for row: DeviceRow) -> Bool {
        guard row.status == .connected else { return false }
        if isReverseCastingByDevice[row.deviceId] == true { return true }
        return isStreaming && appDelegate?.pipelineHub?.displayID(for: row.deviceId) != nil
    }

    func quickActionState(
        for deviceId: Data,
        feature: DeviceHubFeature
    ) -> FeatureLaunchState {
        quickActionStates[QuickActionKey(deviceId: deviceId, feature: feature)] ?? .idle
    }

    func requestWebcam(for deviceId: Data) {
        appDelegate?.networkServer?.requestWebcam(deviceId: deviceId)
    }

    /// Mac-initiated feature launch with on-demand Android permission handshake.
    func triggerQuickAction(_ feature: DeviceHubFeature, for deviceId: Data) {
        guard let server = appDelegate?.networkServer else { return }
        let key = QuickActionKey(deviceId: deviceId, feature: feature)

        if case .awaitingPermission = quickActionStates[key] {
            return
        }

        if let requestId = server.requestFeatureStart(feature, deviceId: deviceId) {
            quickActionStates[key] = .requesting(requestId: requestId)
            scheduleActionTimeout(key: key, requestId: requestId)
            return
        }

        // Graceful fallback for older Android clients without 0x0040.
        if feature == .reverseCast {
            quickActionStates[key] = .failed("Open Duetoo on device to start Reverse Cast")
            scheduleAutoReset(key: key, delaySeconds: 4)
            return
        }
        applyMacSideFeatureStart(feature, for: deviceId)
        quickActionStates[key] = .started
        scheduleAutoReset(key: key, delaySeconds: 2)
    }

    func handleFeatureStartStatus(
        deviceId: Data,
        status: FeatureStartStatus
    ) {
        let key = QuickActionKey(deviceId: deviceId, feature: status.feature)
        switch status.status {
        case .awaitingPermission:
            quickActionStates[key] = .awaitingPermission(requestId: status.requestId)
            scheduleActionTimeout(key: key, requestId: status.requestId)

        case .started, .alreadyActive:
            clearActionTimeout(for: key)
            applyMacSideFeatureStart(status.feature, for: deviceId)
            quickActionStates[key] = .started
            scheduleAutoReset(key: key, delaySeconds: 2)

        case .denied:
            clearActionTimeout(for: key)
            let msg = status.detail.isEmpty ? "Permission denied" : status.detail
            quickActionStates[key] = .failed(msg)
            scheduleAutoReset(key: key, delaySeconds: 4)

        case .unavailable:
            clearActionTimeout(for: key)
            let msg = status.detail.isEmpty ? "Unavailable on device" : status.detail
            quickActionStates[key] = .failed(msg)
            scheduleAutoReset(key: key, delaySeconds: 4)
        }
    }

    private func applyMacSideFeatureStart(
        _ feature: DeviceHubFeature,
        for deviceId: Data
    ) {
        switch feature {
        case .extendDisplay:
            appDelegate?.networkServer?.stopReverseCast(for: deviceId)
            appDelegate?.applyDisplayModeFromUI(deviceId: deviceId, mode: .extend)
            appDelegate?.startStreamingFromUI(for: deviceId)
        case .reverseCast:
            break
        case .fileDrop:
            appDelegate?.networkServer?.setFilesEnabled(true, deviceId: deviceId)
            selectedTab = .fileDrop
        case .sharedClipboard:
            appDelegate?.networkServer?.setClipboardMode(deviceId: deviceId, mode: .both)
        case .notifications:
            appDelegate?.networkServer?.setNotificationsEnabled(true, deviceId: deviceId)
        }
        refresh()
    }

    private func scheduleActionTimeout(key: QuickActionKey, requestId: UInt32) {
        clearActionTimeout(for: key)
        let timeoutSec = Self.permissionTimeoutSeconds
        actionTimeouts[key] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: timeoutSec * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                switch self.quickActionStates[key] {
                case .requesting(let id) where id == requestId,
                     .awaitingPermission(let id) where id == requestId:
                    self.quickActionStates[key] = .failed("Timed out waiting for device")
                    self.scheduleAutoReset(key: key, delaySeconds: 4)
                default:
                    break
                }
            }
        }
    }

    private func scheduleAutoReset(key: QuickActionKey, delaySeconds: UInt64) {
        clearActionTimeout(for: key)
        actionTimeouts[key] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delaySeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.quickActionStates[key] = .idle
            }
        }
    }

    private func clearActionTimeout(for key: QuickActionKey) {
        actionTimeouts[key]?.cancel()
        actionTimeouts[key] = nil
    }

    static func inferFormFactor(
        name: String,
        hello: HelloMessage?
    ) -> DeviceFormFactor {
        let lower = name.lowercased()
        if lower.contains("pad") || lower.contains("tab") || lower.contains("tablet") {
            return .tablet
        }
        if lower.contains("phone") || lower.contains("pixel") || lower.contains("galaxy s") {
            return .phone
        }
        if let hello, hello.widthPx > 0, hello.heightPx > 0 {
            let shortSide = min(hello.widthPx, hello.heightPx)
            let longSide = max(hello.widthPx, hello.heightPx)
            let aspect = Double(longSide) / Double(shortSide)
            return aspect <= 1.7 ? .tablet : .phone
        }
        return .tablet
    }
}
