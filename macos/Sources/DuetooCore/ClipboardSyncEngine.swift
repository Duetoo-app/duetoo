import Foundation

/// Commands produced by the per-peer sync engine (adapters execute them).
public enum ClipboardCommand: Equatable, Sendable {
    case sendState(ClipboardStateBits)
    case sendText(clipId: UInt64, flags: UInt8, text: Data)
    case reply(clipId: UInt64, result: ClipboardResultCode, streamId: UInt32)
    case apply(text: Data, clipId: UInt64, concealed: Bool)
    case indicate(ClipboardIndicatorEvent)
    case wakeAt(Int)
}

/// Inputs that drive the pure engine.
public enum ClipboardEngineInput: Equatable, Sendable {
    case sessionReady(localState: ClipboardStateBits, peerMaxTextBytes: Int)
    case peerState(ClipboardStateBits)
    case localStateChanged(ClipboardStateBits)
    case permissionChanged(DevicePermission)
    case localChange(
        changeCount: Int,
        types: PasteboardTypeSnapshot,
        text: Data?,
        marker: Data?,
        now: Int
    )
    case tick(now: Int)
    case remoteText(
        clipId: UInt64,
        flags: UInt8,
        text: Data,
        streamId: UInt32,
        now: Int
    )
    case remoteResult(clipId: UInt64, result: ClipboardResultCode)
    case writeCompleted(ClipboardWriteResult, clipId: UInt64, text: Data)
    case macOSBlocked
    case close
}

/// Per-peer clipboard sync engine (Spec 022 §2.5–2.6). Pure; clock injected.
public final class ClipboardSyncEngine {
    public struct Config: Equatable, Sendable {
        public var timing: ClipboardTiming
        public var requireControlToAccept: Bool
        /// When false, that loop-prevention layer is skipped (for isolated tests).
        public var useOwnChangeCount: Bool
        public var useOwnMarker: Bool
        public var useContentEquality: Bool
        public var useClipIdDedupe: Bool
        public var useConflictLocalWins: Bool

        public init(
            timing: ClipboardTiming = .defaults,
            requireControlToAccept: Bool = true,
            useOwnChangeCount: Bool = true,
            useOwnMarker: Bool = true,
            useContentEquality: Bool = true,
            useClipIdDedupe: Bool = true,
            useConflictLocalWins: Bool = true
        ) {
            self.timing = timing
            self.requireControlToAccept = requireControlToAccept
            self.useOwnChangeCount = useOwnChangeCount
            self.useOwnMarker = useOwnMarker
            self.useContentEquality = useContentEquality
            self.useClipIdDedupe = useClipIdDedupe
            self.useConflictLocalWins = useConflictLocalWins
        }
    }

    private let config: Config
    private let clipIdGenerator: () -> UInt64

    private var localState: ClipboardStateBits = []
    private var peerState: ClipboardStateBits?
    private var permission: DevicePermission = .viewOnly
    private var peerMaxTextBytes = ClipboardLimits.defaultMaxTextBytes
    private var ready = false
    private var closed = false
    private var blockedByMacOS = false

    private var baselineChangeCount: Int?
    private var lastSeenChangeCount: Int?
    private var ownChangeCount: Int?
    private var ownClipId: UInt64?
    private var lastAppliedText: Data?
    private var lastSentText: Data?
    private var recentClipIds: [UInt64] = []

    private var pendingText: Data?
    private var pendingSince: Int?
    private var lastChangeAt: Int?
    private var lastSendAt: Int?
    private var inboundTokens: Int
    private var inboundRefillAt: Int?

    public init(
        config: Config = Config(),
        permission: DevicePermission = .viewOnly,
        clipIdGenerator: @escaping () -> UInt64 = {
            UInt64.random(in: .min ... .max)
        }
    ) {
        self.config = config
        self.permission = permission
        self.clipIdGenerator = clipIdGenerator
        self.inboundTokens = config.timing.inboundBurst
    }

    @discardableResult
    // swiftlint:disable:next cyclomatic_complexity
    public func handle(_ input: ClipboardEngineInput) -> [ClipboardCommand] {
        guard !closed else { return [] }
        switch input {
        case .sessionReady(let local, let peerMax):
            return onReady(local: local, peerMax: peerMax)
        case .peerState(let bits):
            peerState = bits
            return []
        case .localStateChanged(let bits):
            localState = bits
            return ready ? [.sendState(bits)] : []
        case .permissionChanged(let next):
            permission = next
            return []
        case .localChange(let changeCount, let types, let text, let marker, let now):
            return onLocalChange(
                changeCount: changeCount,
                types: types,
                text: text,
                marker: marker,
                now: now
            )
        case .tick(let now):
            return onTick(now: now)
        case .remoteText(let clipId, let flags, let text, let streamId, let now):
            return onRemote(
                clipId: clipId,
                flags: flags,
                text: text,
                streamId: streamId,
                now: now
            )
        case .remoteResult(_, let result):
            return [.indicate(.result(result))]
        case .writeCompleted(let result, let clipId, let text):
            return onWriteCompleted(result, clipId: clipId, text: text)
        case .macOSBlocked:
            blockedByMacOS = true
            return [.indicate(.blockedByMacOS)]
        case .close:
            closed = true
            pendingText = nil
            lastAppliedText = nil
            lastSentText = nil
            return []
        }
    }

    public var isPollingNeeded: Bool {
        ready && !closed && !blockedByMacOS
            && localState.contains(.sending)
            && (peerState?.contains(.accepting) ?? false)
    }

    public var hasPendingLocalChange: Bool { pendingText != nil }

    private func onReady(local: ClipboardStateBits, peerMax: Int) -> [ClipboardCommand] {
        ready = true
        localState = local
        peerMaxTextBytes = min(peerMax, ClipboardLimits.hardMaxTextBytes)
        return [.sendState(local)]
    }

    private func onLocalChange(
        changeCount: Int,
        types: PasteboardTypeSnapshot,
        text: Data?,
        marker: Data?,
        now: Int
    ) -> [ClipboardCommand] {
        if baselineChangeCount == nil {
            baselineChangeCount = changeCount
            lastSeenChangeCount = changeCount
            return []
        }
        if changeCount == lastSeenChangeCount { return [] }
        lastSeenChangeCount = changeCount

        if config.useOwnChangeCount, changeCount == ownChangeCount {
            return []
        }
        if config.useOwnMarker,
           ClipboardPolicy.isOwnMarker(
               types: types.types,
               markerClipId: marker,
               expectedClipId: ownClipId
           ) {
            return []
        }
        if let pre = ClipboardPolicy.precheck(types) {
            return [.indicate(.skipped(pre))]
        }
        guard let text else {
            blockedByMacOS = true
            return [.indicate(.blockedByMacOS)]
        }
        if let skip = ClipboardPolicy.checkText(text, maxTextBytes: peerMaxTextBytes) {
            return [.indicate(.skipped(skip))]
        }
        if config.useContentEquality,
           text == lastAppliedText || text == lastSentText {
            return [.indicate(.skipped(.contentEqual))]
        }
        pendingText = text
        if pendingSince == nil { pendingSince = now }
        lastChangeAt = now
        return wakeCommands(now: now)
    }

    private func onTick(now: Int) -> [ClipboardCommand] {
        guard let text = pendingText else { return [] }
        let since = pendingSince ?? now
        let quiet = now - (lastChangeAt ?? now)
        let waited = now - since
        let quietEnough = quiet >= config.timing.debounceMs
        let maxWait = waited >= config.timing.maxWaitMs
        guard quietEnough || maxWait else {
            return wakeCommands(now: now)
        }
        if let lastSendAt, now - lastSendAt < config.timing.minSendIntervalMs {
            return [.wakeAt(lastSendAt + config.timing.minSendIntervalMs)]
        }
        guard ClipboardConsent.maySend(local: localState, peer: peerState) else {
            pendingText = nil
            pendingSince = nil
            return []
        }
        pendingText = nil
        pendingSince = nil
        lastChangeAt = nil
        lastSendAt = now
        lastSentText = text
        let clipId = clipIdGenerator()
        return [
            .sendText(clipId: clipId, flags: 0, text: text),
            .indicate(.synced(direction: .macToDevice, byteCount: text.count))
        ]
    }

    private func onRemote(
        clipId: UInt64,
        flags: UInt8,
        text: Data,
        streamId: UInt32,
        now: Int
    ) -> [ClipboardCommand] {
        refillInbound(now: now)
        if inboundTokens <= 0 {
            return [.reply(clipId: clipId, result: .rateLimited, streamId: streamId)]
        }
        inboundTokens -= 1

        if config.useClipIdDedupe, recentClipIds.contains(clipId) {
            return [.reply(clipId: clipId, result: .duplicate, streamId: streamId)]
        }
        rememberClipId(clipId)

        if !ClipboardConsent.mayApply(
            local: localState,
            permission: permission,
            requireControl: config.requireControlToAccept
        ) {
            return [.reply(clipId: clipId, result: .notAccepting, streamId: streamId)]
        }
        if config.useConflictLocalWins, pendingText != nil {
            return [.reply(clipId: clipId, result: .superseded, streamId: streamId)]
        }
        if text.isEmpty || String(data: text, encoding: .utf8) == nil {
            return [.reply(clipId: clipId, result: .invalid, streamId: streamId)]
        }
        if text.count > ClipboardLimits.hardMaxTextBytes {
            return [.reply(clipId: clipId, result: .tooLarge, streamId: streamId)]
        }
        let concealed = (flags & 1) == 1
        return [
            .apply(text: text, clipId: clipId, concealed: concealed),
            .reply(clipId: clipId, result: .applied, streamId: streamId),
            .indicate(.synced(direction: .deviceToMac, byteCount: text.count))
        ]
    }

    private func onWriteCompleted(
        _ result: ClipboardWriteResult,
        clipId: UInt64,
        text: Data
    ) -> [ClipboardCommand] {
        if result.failed || !result.readBackMatches {
            return [.indicate(.result(.writeFailed))]
        }
        ownChangeCount = result.newChangeCount
        ownClipId = clipId
        lastAppliedText = text
        return []
    }

    private func wakeCommands(now: Int) -> [ClipboardCommand] {
        let debounceAt = (lastChangeAt ?? now) + config.timing.debounceMs
        let maxAt = (pendingSince ?? now) + config.timing.maxWaitMs
        return [.wakeAt(min(debounceAt, maxAt))]
    }

    private func refillInbound(now: Int) {
        let rate = max(config.timing.inboundPerSecond, 1)
        if inboundRefillAt == nil {
            inboundRefillAt = now
            return
        }
        let elapsed = now - (inboundRefillAt ?? now)
        let add = elapsed * rate / 1_000
        if add > 0 {
            inboundTokens = min(
                config.timing.inboundBurst,
                inboundTokens + add
            )
            inboundRefillAt = now
        }
    }

    private func rememberClipId(_ clipId: UInt64) {
        recentClipIds.append(clipId)
        if recentClipIds.count > 8 {
            recentClipIds.removeFirst(recentClipIds.count - 8)
        }
    }
}
