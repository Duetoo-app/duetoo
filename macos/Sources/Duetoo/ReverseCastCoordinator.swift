import AppKit
import DuetooCore
import Foundation

// swiftlint:disable type_body_length
/// Bridges ReverseCastHandler effects to viewer window / decoder / prompts.
final class ReverseCastCoordinator {
    private let prompt = CastPromptPresenter()
    private let adbBridge = AdbInputBridge()
    private var windows: [Data: CastViewerWindowController] = [:]
    private var decoders: [Data: CastVideoDecoder] = [:]
    private var deviceNames: [Data: String] = [:]
    private var controlStates: [Data: CastControlState] = [:]
    private var streamSizes: [Data: (width: Int, height: Int)] = [:]
    private var streamCodecs: [Data: ReverseCastCodec] = [:]
    private var activeRoutes: [Data: EnhancedInputRoute] = [:]
    private var dismissedBanners: Set<Data> = []
    private var attachedAdbDevices: [AdbDeviceDescriptor] = []
    private var transferPollTimers: [Data: Timer] = [:]
    private var transferPollGraceTicks: [Data: Int] = [:]
    private var lastLoggedTransferState: [Data: String] = [:]
    private var suspended: Set<Data> = []
    private weak var handler: ReverseCastHandler?
    var onLocalVideoSuspend: ((Data, Bool) -> Void)?
    var onCastWindowOpened: ((Data) -> Void)?
    var onExcludingWindowsChanged: (() -> Void)?
    var physicalScreenSizeProvider: ((Data) -> (width: Int, height: Int)?)?
    var onPointerEvent: ((Data, CastPointerEvent) -> Void)?
    var onKeyEvent: ((Data, CastKeyEvent) -> Void)?
    var onNavAction: ((Data, CastNavAction) -> Void)?
    var onDropFiles: ((Data, [URL]) -> String?)?
    var transferSnapshotsProvider: ((Data) -> [TransferSnapshot])?

    init() {
        adbBridge.onAttachedDevicesChanged = { [weak self] devices in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.attachedAdbDevices = devices
                for deviceId in self.windows.keys {
                    self.recomputeInputMode(for: deviceId)
                }
            }
        }
    }

    func updateControlState(_ state: CastControlState, for deviceId: Data) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.controlStates[deviceId] = state
            self.recomputeInputMode(for: deviceId)
        }
    }

    func attach(handler: ReverseCastHandler) {
        self.handler = handler
    }

    func setDeviceName(_ name: String, for deviceId: Data) {
        deviceNames[deviceId] = name
    }

    var suspendedDeviceIds: Set<Data> { suspended }

    @MainActor
    func isCasting(deviceId: Data) -> Bool {
        windows[deviceId] != nil
    }

    @MainActor
    func windowNumber(for deviceId: Data) -> Int? {
        windows[deviceId]?.window?.windowNumber
    }

    @MainActor
    func stopCast(for deviceId: Data) {
        guard windows[deviceId] != nil else { return }
        closeWindow(for: deviceId)
    }

    func handleEffects(
        deviceId: Data,
        effects: [ReverseCastSession.Effect],
        acceptUser: ((Bool) -> Void)?,
        declineUser: (() -> Void)?
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.handleEffectsOnMain(
                deviceId: deviceId,
                effects: effects,
                acceptUser: acceptUser,
                declineUser: declineUser
            )
        }
    }

    @MainActor
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func handleEffectsOnMain(
        deviceId: Data,
        effects: [ReverseCastSession.Effect],
        acceptUser: ((Bool) -> Void)?,
        declineUser: (() -> Void)?
    ) {
        for effect in effects {
            switch effect {
            case .promptUser:
                let name = deviceNames[deviceId] ?? "Device"
                prompt.present(
                    deviceName: name,
                    onShow: { always in acceptUser?(always) },
                    onDecline: { declineUser?() }
                )
            case .openWindow:
                openWindow(for: deviceId)
            case .updateWindow(let config):
                let window = windows[deviceId] ?? openWindow(for: deviceId)
                streamSizes[deviceId] = (Int(config.width), Int(config.height))
                streamCodecs[deviceId] = config.codec
                DuetooLog.log(
                    "ReverseCast updateWindow \(config.width)x\(config.height) " +
                    "codec=\(config.codec) fps=\(config.fps)"
                )
                window.setStatus("Live")
                window.applyLayout(
                    streamWidth: Int(config.width),
                    streamHeight: Int(config.height)
                )
                let decoder = decoders[deviceId]
                    ?? CastVideoDecoder(layer: window.sampleBufferLayer)
                decoders[deviceId] = decoder
                decoder.flush()
            case .presentFrame(let unit):
                guard let decoder = decoders[deviceId],
                      let window = windows[deviceId]
                else { continue }
                let codec = streamCodecs[deviceId] ?? .avc
                let prepared = AnnexB.prepareSample(unit.data, codec: codec)
                if unit.frameSeq <= 5 || unit.isKey {
                    DuetooLog.log(
                        "ReverseCast presentFrame seq=\(unit.frameSeq) key=\(unit.isKey) " +
                        "bytes=\(unit.data.count) hasPS=\(prepared?.parameterSets != nil)"
                    )
                }
                if let sample = prepared, sample.parameterSets != nil {
                    decoder.configure(
                        from: sample,
                        config: CastConfig(
                            configSeq: unit.configSeq,
                            codec: codec,
                            width: UInt16(
                                streamSizes[deviceId]?.width
                                    ?? Int(window.window?.contentAspectRatio.width ?? 1)
                            ),
                            height: UInt16(
                                streamSizes[deviceId]?.height
                                    ?? Int(window.window?.contentAspectRatio.height ?? 1)
                            ),
                            fps: 30,
                            rotation: 0
                        )
                    )
                }
                decoder.feed(
                    accessUnit: unit.data,
                    codec: codec,
                    ptsMs: unit.ptsMs
                )
            case .showState(let state):
                windows[deviceId]?.setStatus(label(for: state))
            case .closeWindow:
                closeWindow(for: deviceId)
            case .suspendLocalVideo(let flag):
                _ = VideoRoutePlan.withSuspend(
                    deviceId: deviceId,
                    suspended: flag,
                    into: &suspended
                )
                onLocalVideoSuspend?(deviceId, flag)
            default:
                break
            }
        }
    }

    @MainActor
    @discardableResult
    private func openWindow(for deviceId: Data) -> CastViewerWindowController {
        if let existing = windows[deviceId] { return existing }
        let name = deviceNames[deviceId] ?? "Device"
        let controller = CastViewerWindowController(deviceName: name)
        controller.onClose = { [weak self] in
            self?.handlerClose(deviceId)
        }
        controller.onPointerEvent = { [weak self] event in
            self?.dispatchPointer(event, deviceId: deviceId)
        }
        controller.onKeyEvent = { [weak self] event in
            self?.dispatchKey(event, deviceId: deviceId)
        }
        controller.onNavAction = { [weak self] action in
            self?.dispatchNav(action, deviceId: deviceId)
        }
        controller.onEnableEnhanced = { [weak self] in
            guard let self else { return }
            self.adbBridge.setOptedIn(true, for: deviceId)
            self.recomputeInputMode(for: deviceId)
        }
        controller.onDismissEnhanced = { [weak self] in
            guard let self else { return }
            self.dismissedBanners.insert(deviceId)
            self.recomputeInputMode(for: deviceId)
        }
        controller.onDropFiles = { [weak self] urls in
            self?.handleDropFiles(urls, deviceId: deviceId)
        }
        windows[deviceId] = controller
        recomputeInputMode(for: deviceId)
        adbBridge.startMonitoring()
        decoders[deviceId] = CastVideoDecoder(
            layer: controller.sampleBufferLayer
        )
        controller.setStatus("Waiting for the phone to allow screen capture")
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        onCastWindowOpened?(deviceId)
        onExcludingWindowsChanged?()
        return controller
    }

    @MainActor
    private func closeWindow(for deviceId: Data) {
        stopTransferPolling(for: deviceId)
        windows[deviceId]?.close()
        windows.removeValue(forKey: deviceId)
        decoders.removeValue(forKey: deviceId)
        streamSizes.removeValue(forKey: deviceId)
        activeRoutes.removeValue(forKey: deviceId)
        if windows.isEmpty {
            adbBridge.stopMonitoring()
        }
        onExcludingWindowsChanged?()
    }

    @MainActor
    private func handleDropFiles(_ urls: [URL], deviceId: Data) {
        guard let window = windows[deviceId] else { return }
        if let error = onDropFiles?(deviceId, urls) {
            window.showTransferStatus(
                text: error,
                progress: nil,
                isError: true,
                autoClear: true
            )
            return
        }
        startTransferPolling(for: deviceId)
    }

    @MainActor
    private func startTransferPolling(for deviceId: Data) {
        stopTransferPolling(for: deviceId)
        transferPollGraceTicks[deviceId] = 6
        let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollTransferStatus(for: deviceId)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        transferPollTimers[deviceId] = timer
    }

    @MainActor
    private func stopTransferPolling(for deviceId: Data) {
        transferPollTimers[deviceId]?.invalidate()
        transferPollTimers.removeValue(forKey: deviceId)
        transferPollGraceTicks.removeValue(forKey: deviceId)
        lastLoggedTransferState.removeValue(forKey: deviceId)
    }

    @MainActor
    private func pollTransferStatus(for deviceId: Data) {
        guard let window = windows[deviceId] else {
            stopTransferPolling(for: deviceId)
            return
        }
        let snaps = (transferSnapshotsProvider?(deviceId) ?? []).filter { $0.direction == .outbound }
        if let active = snaps.first(where: { isInFlight($0.state) }) {
            transferPollGraceTicks[deviceId] = 0
            let pct = Int((active.progress * 100).rounded())
            let stateKey = "\(active.state)-\(pct / 25)"
            if lastLoggedTransferState[deviceId] != stateKey {
                lastLoggedTransferState[deviceId] = stateKey
                DuetooLog.log(
                    "FileDrop cast state: \(active.sanitizedName) " +
                    "state=\(active.state) bytes=\(active.bytesTransferred)/\(active.fileSize) (\(pct)%)"
                )
            }
            window.showTransferStatus(
                text: "\(active.sanitizedName) · \(pct)%",
                progress: active.progress,
                isError: false,
                autoClear: false
            )
            return
        }
        if let latest = snaps.last {
            DuetooLog.log(
                "FileDrop cast transfer finished: \(latest.sanitizedName) " +
                "state=\(latest.state) bytes=\(latest.bytesTransferred)/\(latest.fileSize)"
            )
            stopTransferPolling(for: deviceId)
            presentCompletedTransfer(latest.state, on: window)
            return
        }
        let remaining = (transferPollGraceTicks[deviceId] ?? 0) - 1
        if remaining <= 0 {
            stopTransferPolling(for: deviceId)
            window.clearTransferStatus()
        } else {
            transferPollGraceTicks[deviceId] = remaining
        }
    }

    @MainActor
    private func presentCompletedTransfer(
        _ state: TransferState,
        on window: CastViewerWindowController
    ) {
        switch state {
        case .completed:
            window.showTransferStatus(text: "Saved to Downloads/Duetoo", progress: 1.0, isError: false, autoClear: true)
        case .declined:
            window.showTransferStatus(text: "Transfer declined", progress: nil, isError: true, autoClear: true)
        case .cancelled:
            window.showTransferStatus(text: "Transfer cancelled", progress: nil, isError: true, autoClear: true)
        case .interrupted:
            window.showTransferStatus(text: "Transfer interrupted", progress: nil, isError: true, autoClear: true)
        case .failed:
            window.showTransferStatus(text: "Transfer failed", progress: nil, isError: true, autoClear: true)
        default:
            window.clearTransferStatus()
        }
    }

    private func isInFlight(_ state: TransferState) -> Bool {
        switch state {
        case .offered, .awaitingConsent, .accepted, .transferring, .verifying:
            return true
        case .completed, .declined, .cancelled, .interrupted, .failed:
            return false
        }
    }

    @MainActor
    private func recomputeInputMode(for deviceId: Data) {
        let standard = controlStates[deviceId]
            ?? CastControlState(mode: .off, reason: .castInactive)
        let matchedSerial = AdbSerialMatcher.match(
            deviceName: deviceNames[deviceId] ?? "",
            attached: attachedAdbDevices
        )
        let decision = EnhancedInputModePolicy.evaluate(
            standardState: standard,
            adbSerial: matchedSerial,
            enhancedOptIn: adbBridge.isOptedIn(for: deviceId),
            bannerDismissed: dismissedBanners.contains(deviceId)
        )
        activeRoutes[deviceId] = decision.route
        DuetooLog.log(
            "ReverseCast inputMode: standard=\(standard.mode) reason=\(standard.reason) " +
            "effective=\(decision.effectiveMode) route=\(decision.route)"
        )
        windows[deviceId]?.setControlState(
            CastControlState(mode: decision.effectiveMode, reason: standard.reason)
        )
        windows[deviceId]?.setEnhancedOfferVisible(decision.showOfferBanner)
    }

    private func dispatchPointer(_ event: CastPointerEvent, deviceId: Data) {
        switch activeRoutes[deviceId] ?? .none {
        case .enhancedAdb(let serial):
            let size = effectiveInputSize(for: deviceId)
            adbBridge.sendPointer(
                event,
                serial: serial,
                screenWidth: size.width,
                screenHeight: size.height
            )
        case .standardWire:
            onPointerEvent?(deviceId, event)
        case .none:
            break
        }
    }

    /// Maps normalized coordinates onto the device's physical display size
    /// oriented to match the active Reverse Cast stream (never the downscaled
    /// encoder frame size, which shifts taps toward top-left).
    private func effectiveInputSize(for deviceId: Data) -> (width: Int, height: Int) {
        let stream = streamSizes[deviceId] ?? (1080, 1920)
        guard let physical = physicalScreenSizeProvider?(deviceId),
              physical.width > 0, physical.height > 0
        else { return stream }
        let shortSide = min(physical.width, physical.height)
        let longSide = max(physical.width, physical.height)
        return stream.width >= stream.height ? (longSide, shortSide) : (shortSide, longSide)
    }

    private func dispatchKey(_ event: CastKeyEvent, deviceId: Data) {
        switch activeRoutes[deviceId] ?? .none {
        case .enhancedAdb(let serial):
            if !adbBridge.sendKey(event, serial: serial) {
                onKeyEvent?(deviceId, event)
            }
        case .standardWire:
            onKeyEvent?(deviceId, event)
        case .none:
            break
        }
    }

    private func dispatchNav(_ action: CastNavAction, deviceId: Data) {
        switch activeRoutes[deviceId] ?? .none {
        case .enhancedAdb(let serial):
            adbBridge.sendNav(action, serial: serial)
        case .standardWire:
            onNavAction?(deviceId, action)
        case .none:
            break
        }
    }

    private func handlerClose(_ deviceId: Data) {
        DispatchQueue.main.async { [weak self] in
            self?.closeWindow(for: deviceId)
        }
    }

    private func label(for state: ReverseCastLiveState) -> String {
        switch state {
        case .live: return "Live"
        case .pausedByUser: return "Paused"
        case .contentHidden: return "App hidden"
        case .screenOff: return "Screen off"
        }
    }
}
// swiftlint:enable type_body_length
