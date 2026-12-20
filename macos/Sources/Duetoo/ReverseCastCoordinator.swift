import AppKit
import DuetooCore
import Foundation

/// Bridges ReverseCastHandler effects to viewer window / decoder / prompts.
final class ReverseCastCoordinator {
    private let prompt = CastPromptPresenter()
    private var windows: [Data: CastViewerWindowController] = [:]
    private var decoders: [Data: CastVideoDecoder] = [:]
    private var deviceNames: [Data: String] = [:]
    private var controlStates: [Data: CastControlState] = [:]
    private var suspended: Set<Data> = []
    private weak var handler: ReverseCastHandler?
    var onLocalVideoSuspend: ((Data, Bool) -> Void)?
    var onExcludingWindowsChanged: (() -> Void)?
    var onPointerEvent: ((Data, CastPointerEvent) -> Void)?
    var onKeyEvent: ((Data, CastKeyEvent) -> Void)?
    var onNavAction: ((Data, CastNavAction) -> Void)?

    func updateControlState(_ state: CastControlState, for deviceId: Data) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.controlStates[deviceId] = state
            self.windows[deviceId]?.setControlState(state)
        }
    }

    func attach(handler: ReverseCastHandler) {
        self.handler = handler
    }

    func setDeviceName(_ name: String, for deviceId: Data) {
        deviceNames[deviceId] = name
    }

    var suspendedDeviceIds: Set<Data> { suspended }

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
                if let sample = AnnexB.prepareSample(unit.data, codec: .avc),
                   sample.parameterSets != nil {
                    decoder.configure(
                        from: sample,
                        config: CastConfig(
                            configSeq: unit.configSeq,
                            codec: .avc,
                            width: UInt16(
                                window.window?.contentAspectRatio.width ?? 1
                            ),
                            height: UInt16(
                                window.window?.contentAspectRatio.height ?? 1
                            ),
                            fps: 30,
                            rotation: 0
                        )
                    )
                }
                decoder.feed(
                    accessUnit: unit.data,
                    codec: .avc,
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
            self?.onPointerEvent?(deviceId, event)
        }
        controller.onKeyEvent = { [weak self] event in
            self?.onKeyEvent?(deviceId, event)
        }
        controller.onNavAction = { [weak self] action in
            self?.onNavAction?(deviceId, action)
        }
        if let state = controlStates[deviceId] {
            controller.setControlState(state)
        }
        windows[deviceId] = controller
        decoders[deviceId] = CastVideoDecoder(
            layer: controller.sampleBufferLayer
        )
        controller.setStatus("Waiting for the phone to allow screen capture")
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        onExcludingWindowsChanged?()
        return controller
    }

    @MainActor
    private func closeWindow(for deviceId: Data) {
        windows[deviceId]?.close()
        windows.removeValue(forKey: deviceId)
        decoders.removeValue(forKey: deviceId)
        onExcludingWindowsChanged?()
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
