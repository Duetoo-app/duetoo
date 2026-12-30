import Foundation

/// Multi-device Mac hub: fan-out, relay with excludeDeviceId, global pause.
public final class ClipboardHub {
    public struct DeviceSession {
        public var deviceId: Data
        public var engine: ClipboardSyncEngine
        public var mode: ClipboardMode
        public var permission: DevicePermission
        public var peerAccepting: Bool

        public init(
            deviceId: Data,
            engine: ClipboardSyncEngine,
            mode: ClipboardMode,
            permission: DevicePermission,
            peerAccepting: Bool = false
        ) {
            self.deviceId = deviceId
            self.engine = engine
            self.mode = mode
            self.permission = permission
            self.peerAccepting = peerAccepting
        }
    }

    public private(set) var devices: [Data: DeviceSession] = [:]
    public private(set) var paused = false
    public var relayEnabled: Bool

    private let pasteboard: PasteboardPort
    private let consent: ClipboardConsentStore
    private let timing: ClipboardTiming
    private var lastPolledChangeCount: Int?

    public init(
        pasteboard: PasteboardPort,
        consent: ClipboardConsentStore,
        timing: ClipboardTiming = .defaults,
        relayEnabled: Bool = true
    ) {
        self.pasteboard = pasteboard
        self.consent = consent
        self.timing = timing
        self.relayEnabled = relayEnabled
    }

    public var shouldPoll: Bool {
        !paused && devices.values.contains { session in
            session.mode.includesMacToDevice && session.peerAccepting
                && session.engine.isPollingNeeded
        }
    }

    public func attach(
        deviceId: Data,
        record: TrustRecord?,
        permission: DevicePermission,
        peerMaxTextBytes: Int,
        clipIdGenerator: (() -> UInt64)? = nil
    ) -> [ClipboardHubEvent] {
        let mode = consent.mode(for: deviceId, record: record)
        let engine = ClipboardSyncEngine(
            config: ClipboardSyncEngine.Config(timing: timing),
            permission: permission,
            clipIdGenerator: clipIdGenerator ?? { UInt64.random(in: .min ... .max) }
        )
        let local = ClipboardConsent.macState(mode: mode, permission: permission)
        devices[deviceId] = DeviceSession(
            deviceId: deviceId,
            engine: engine,
            mode: mode,
            permission: permission
        )
        return tag(
            deviceId,
            engine.handle(
                .sessionReady(localState: local, peerMaxTextBytes: peerMaxTextBytes)
            )
        )
    }

    public func detach(deviceId: Data) {
        _ = devices[deviceId]?.engine.handle(.close)
        devices.removeValue(forKey: deviceId)
    }

    public func forget(deviceId: Data) {
        consent.remove(deviceId: deviceId)
        detach(deviceId: deviceId)
    }

    public func setPaused(_ value: Bool) -> [ClipboardHubEvent] {
        paused = value
        return value ? [.indicate(deviceId: nil, .paused)] : []
    }

    public func setMode(
        _ mode: ClipboardMode,
        deviceId: Data,
        epoch: TrustEpoch
    ) -> [ClipboardHubEvent] {
        consent.setMode(mode, for: deviceId, epoch: epoch)
        guard var session = devices[deviceId] else { return [] }
        session.mode = mode
        devices[deviceId] = session
        let bits = ClipboardConsent.macState(mode: mode, permission: session.permission)
        return tag(deviceId, session.engine.handle(.localStateChanged(bits)))
    }

    public func setPermission(
        _ permission: DevicePermission,
        deviceId: Data
    ) -> [ClipboardHubEvent] {
        guard var session = devices[deviceId] else { return [] }
        session.permission = permission
        devices[deviceId] = session
        var events = tag(
            deviceId,
            session.engine.handle(.permissionChanged(permission))
        )
        let bits = ClipboardConsent.macState(mode: session.mode, permission: permission)
        events += tag(deviceId, session.engine.handle(.localStateChanged(bits)))
        return events
    }

    public func peerState(
        _ bits: ClipboardStateBits,
        deviceId: Data
    ) -> [ClipboardHubEvent] {
        guard var session = devices[deviceId] else { return [] }
        session.peerAccepting = bits.contains(.accepting)
        devices[deviceId] = session
        return tag(deviceId, session.engine.handle(.peerState(bits)))
    }

    // swiftlint:disable:next function_parameter_count
    public func remoteText(
        deviceId: Data,
        clipId: UInt64,
        flags: UInt8,
        text: Data,
        streamId: UInt32,
        now: Int
    ) -> [ClipboardHubEvent] {
        guard let session = devices[deviceId] else { return [] }
        let commands = session.engine.handle(
            .remoteText(
                clipId: clipId,
                flags: flags,
                text: text,
                streamId: streamId,
                now: now
            )
        )
        var events = tag(deviceId, commands)
        let applied = commands.contains {
            if case .apply = $0 { return true }
            return false
        }
        if applied, relayEnabled {
            events += relayFanout(
                text: text,
                clipId: clipId,
                flags: flags,
                excludeDeviceId: deviceId
            )
        }
        return events
    }

    public func poll(now: Int) -> [ClipboardHubEvent] {
        guard !paused else { return [] }
        let changeCount = pasteboard.changeCount
        if changeCount == lastPolledChangeCount { return [] }
        lastPolledChangeCount = changeCount

        let types = pasteboard.typeSnapshot()
        let pre = ClipboardPolicy.precheck(types)
        let text: Data?
        if pre == nil {
            text = pasteboard.readString()
            if text == nil {
                return devices.flatMap { id, session in
                    tag(id, session.engine.handle(.macOSBlocked))
                }
            }
        } else {
            text = nil
        }
        let marker = pasteboard.readDuetooMarker()
        var events: [ClipboardHubEvent] = []
        for (id, session) in devices {
            guard session.mode.includesMacToDevice, session.peerAccepting else {
                continue
            }
            if let pre {
                events.append(.indicate(deviceId: id, .skipped(pre)))
                continue
            }
            events += tag(
                id,
                session.engine.handle(
                    .localChange(
                        changeCount: changeCount,
                        types: types,
                        text: text,
                        marker: marker,
                        now: now
                    )
                )
            )
            events += tag(id, session.engine.handle(.tick(now: now)))
        }
        return events
    }

    public func tick(now: Int) -> [ClipboardHubEvent] {
        devices.flatMap { id, session in
            tag(id, session.engine.handle(.tick(now: now)))
        }
    }

    public func applyWrite(
        deviceId: Data,
        text: Data,
        clipId: UInt64,
        concealed: Bool
    ) -> [ClipboardHubEvent] {
        let result = pasteboard.write(text: text, clipId: clipId, concealed: concealed)
        guard let session = devices[deviceId] else { return [] }
        return tag(
            deviceId,
            session.engine.handle(
                .writeCompleted(result, clipId: clipId, text: text)
            )
        )
    }

    private func relayFanout(
        text: Data,
        clipId: UInt64,
        flags: UInt8,
        excludeDeviceId: Data
    ) -> [ClipboardHubEvent] {
        var events: [ClipboardHubEvent] = []
        for (id, session) in devices where id != excludeDeviceId {
            guard session.mode.includesMacToDevice, session.peerAccepting else {
                continue
            }
            events.append(
                .command(
                    deviceId: id,
                    .sendText(clipId: clipId, flags: flags, text: text)
                )
            )
        }
        return events
    }

    private func tag(
        _ deviceId: Data,
        _ commands: [ClipboardCommand]
    ) -> [ClipboardHubEvent] {
        commands.map { .command(deviceId: deviceId, $0) }
    }
}

public enum ClipboardHubEvent: Equatable, Sendable {
    case command(deviceId: Data, ClipboardCommand)
    case indicate(deviceId: Data?, ClipboardIndicatorEvent)
}
