import AppKit
import AVFoundation
import DuetooCore
import Foundation

/// Seam for publishing decoded webcam frames to a `CMIOExtension` virtual camera once signed.
protocol WebcamVirtualCameraSink: AnyObject {
    func publish(accessUnit: Data, codec: ReverseCastCodec, ptsMs: UInt32)
}

/// Bridges `WebcamHandler` (`0x0033 WEBCAM_MIC`) effects to the live preview window and optional
/// `CMIOExtension` frame sink (Spec 027 Phase 1).
final class WebcamCoordinator {
    private var windows: [Data: WebcamPreviewWindowController] = [:]
    private var decoders: [Data: CastVideoDecoder] = [:]
    private var configs: [Data: WebcamAccept] = [:]
    private var deviceNames: [Data: String] = [:]
    private var activeFacings: [Data: WebcamFacing] = [:]
    private var activeTorches: [Data: Bool] = [:]

    weak var virtualCameraSink: WebcamVirtualCameraSink?
    var onSendConfig: ((Data, WebcamConfig) -> Void)?
    var onSendStop: ((Data, WebcamStopReason) -> Void)?

    func setDeviceName(_ name: String, for deviceId: Data) {
        deviceNames[deviceId] = name
    }

    func handleEffects(deviceId: Data, effects: [WebcamSessionEffect]) {
        DispatchQueue.main.async { [weak self] in
            self?.handleEffectsOnMain(deviceId: deviceId, effects: effects)
        }
    }

    @MainActor
    private func handleEffectsOnMain(deviceId: Data, effects: [WebcamSessionEffect]) {
        for effect in effects {
            switch effect {
            case .openPreview(let accept):
                openPreview(for: deviceId, accept: accept)
            case .presentVideoFrame(let frame):
                presentFrame(frame, for: deviceId)
            case .presentAudioFrame:
                break
            case .showDeclined(let reason):
                DuetooLog.log("Webcam declined reason=\(reason)")
                closePreview(for: deviceId)
            case .closePreview:
                closePreview(for: deviceId)
            }
        }
    }

    @MainActor
    private func openPreview(for deviceId: Data, accept: WebcamAccept) {
        configs[deviceId] = accept
        let controller = windows[deviceId] ?? createWindow(for: deviceId)
        controller.setStatus("\(accept.width)×\(accept.height) @ \(accept.fps)fps")
        let decoder = decoders[deviceId] ?? CastVideoDecoder(layer: controller.sampleBufferLayer)
        decoders[deviceId] = decoder
        decoder.flush()
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    private func createWindow(for deviceId: Data) -> WebcamPreviewWindowController {
        let name = deviceNames[deviceId] ?? "Device"
        let controller = WebcamPreviewWindowController(deviceName: name)
        controller.onFlipCamera = { [weak self] facing in
            guard let self else { return }
            self.activeFacings[deviceId] = facing
            let torch = self.activeTorches[deviceId] ?? false
            self.onSendConfig?(deviceId, WebcamConfig(facing: facing, torch: torch))
        }
        controller.onToggleTorch = { [weak self] torch in
            guard let self else { return }
            self.activeTorches[deviceId] = torch
            let facing = self.activeFacings[deviceId] ?? .rear
            self.onSendConfig?(deviceId, WebcamConfig(facing: facing, torch: torch))
        }
        controller.onClose = { [weak self] in
            self?.closePreview(for: deviceId)
            self?.onSendStop?(deviceId, .user)
        }
        windows[deviceId] = controller
        return controller
    }

    @MainActor
    private func presentFrame(_ frame: WebcamVideoFrame, for deviceId: Data) {
        guard let accept = configs[deviceId],
              let decoder = decoders[deviceId]
        else { return }
        let codec: ReverseCastCodec = accept.codec == .hevc ? .hevc : .avc
        if let sample = AnnexB.prepareSample(frame.annexB, codec: codec),
           sample.parameterSets != nil {
            decoder.configure(
                from: sample,
                config: CastConfig(
                    configSeq: 1,
                    codec: codec,
                    width: accept.width,
                    height: accept.height,
                    fps: accept.fps,
                    rotation: accept.rotation
                )
            )
        }
        decoder.feed(accessUnit: frame.annexB, codec: codec, ptsMs: frame.ptsMs)
        virtualCameraSink?.publish(accessUnit: frame.annexB, codec: codec, ptsMs: frame.ptsMs)
    }

    @MainActor
    private func closePreview(for deviceId: Data) {
        windows.removeValue(forKey: deviceId)?.close()
        decoders.removeValue(forKey: deviceId)
        configs.removeValue(forKey: deviceId)
    }
}
