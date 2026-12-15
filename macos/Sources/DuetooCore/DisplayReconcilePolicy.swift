import Foundation

/// Trailing debounce for screen-parameter reconcile (Bean #14).
///
/// Leading edge runs when idle past `minInterval`. Events during the cooldown
/// arm a trailing fire so the last state in a burst is not dropped.
public struct DisplayReconcileDebouncer: Equatable, Sendable {
    public static let minInterval: TimeInterval = 0.35

    public var lastCompletedAt: Date?
    public var trailingFireAt: Date?
    public var hasPending: Bool

    public init(
        lastCompletedAt: Date? = nil,
        trailingFireAt: Date? = nil,
        hasPending: Bool = false
    ) {
        self.lastCompletedAt = lastCompletedAt
        self.trailingFireAt = trailingFireAt
        self.hasPending = hasPending
    }

    public enum Decision: Equatable, Sendable {
        case runNow
        case scheduleTrailing(fireAt: Date)
        case ignore
    }

    public mutating func onEvent(
        now: Date,
        isStreaming: Bool,
        minInterval: TimeInterval = DisplayReconcileDebouncer.minInterval
    ) -> Decision {
        guard isStreaming else {
            hasPending = false
            trailingFireAt = nil
            return .ignore
        }
        let idle: Bool
        if let lastCompletedAt {
            idle = now.timeIntervalSince(lastCompletedAt) >= minInterval
        } else {
            idle = true
        }
        if idle {
            trailingFireAt = nil
            hasPending = false
            return .runNow
        }
        hasPending = true
        let fireAt = now.addingTimeInterval(minInterval)
        trailingFireAt = fireAt
        return .scheduleTrailing(fireAt: fireAt)
    }

    public mutating func markCompleted(at now: Date) {
        lastCompletedAt = now
        hasPending = false
        trailingFireAt = nil
    }

    public mutating func onTimer(now: Date, isStreaming: Bool) -> Bool {
        guard isStreaming else {
            hasPending = false
            trailingFireAt = nil
            return false
        }
        guard hasPending,
              let fireAt = trailingFireAt,
              now >= fireAt else {
            return false
        }
        return true
    }
}

/// Pure reconcile of Duetoo's expected virtual panels vs live CG inventory
/// (Spec 014 lifecycle + Spec 016 Mirror attachment).
///
/// Used when `NSApplication.didChangeScreenParametersNotification` fires so
/// Duetoo does not keep Mirror/Extend UI that disagrees with System Settings.
public enum DisplayReconcilePolicy {
    public enum Issue: Equatable, Sendable {
        /// Mirror panel is independent / past physical — cursor trap.
        case mirrorNotHardwareMirrored(key: String)
        /// Extend panel fell into a HW mirror set or went inactive.
        case extendNotIndependent(key: String)
        /// CG still lists a Duetoo virtual we already released.
        case teardownPending(key: String)
        /// Live Duetoo virtual with no matching expected key.
        case orphanVirtual(displayID: UInt32)
        /// Expected key missing from live inventory (create failed / torn).
        case missingExpected(key: String)
    }

    public struct ExpectedPanel: Equatable, Sendable {
        public var key: String
        public var placement: DisplayArrangementPolicy.PanelPlacement

        public init(
            key: String,
            placement: DisplayArrangementPolicy.PanelPlacement
        ) {
            self.key = key
            self.placement = placement
        }
    }

    public struct LiveVirtual: Equatable, Sendable {
        public var displayID: UInt32
        public var serial: UInt32
        public var isActive: Bool
        public var isHardwareMirrored: Bool
        public var originX: Int
        public var originY: Int
        public var widthPoints: Int
        public var heightPoints: Int
        /// `CGDisplayMirrorsDisplay` — main id, or 0 if not mirroring.
        public var mirrorsDisplayID: UInt32
        /// Manager key if known (mirror-… / extend-…); nil for orphans.
        public var key: String?

        public init(
            displayID: UInt32,
            serial: UInt32,
            isActive: Bool,
            isHardwareMirrored: Bool,
            originX: Int,
            originY: Int = 0,
            widthPoints: Int = 0,
            heightPoints: Int = 0,
            mirrorsDisplayID: UInt32 = 0,
            key: String? = nil
        ) {
            self.displayID = displayID
            self.serial = serial
            self.isActive = isActive
            self.isHardwareMirrored = isHardwareMirrored
            self.originX = originX
            self.originY = originY
            self.widthPoints = widthPoints
            self.heightPoints = heightPoints
            self.mirrorsDisplayID = mirrorsDisplayID
            self.key = key
        }

        public var bounds: DisplayArrangementPolicy.Rect {
            .init(
                x: originX,
                y: originY,
                width: widthPoints,
                height: heightPoints
            )
        }
    }

    public static func issues(
        expected: [ExpectedPanel],
        live: [LiveVirtual],
        pendingTeardownKeys: Set<String> = [],
        pendingTeardownIDs: Set<UInt32> = [],
        sessionPhysicalAnchorMaxX: Int = 0,
        mirrorMainID: UInt32 = 0,
        mirrorMainBounds: DisplayArrangementPolicy.Rect? = nil
    ) -> [Issue] {
        var out: [Issue] = []
        let expectedByKey = Dictionary(
            uniqueKeysWithValues: expected.map { ($0.key, $0) }
        )
        var seenKeys = Set<String>()
        let mainBounds = mirrorMainBounds
            ?? DisplayArrangementPolicy.Rect(x: 0, y: 0, width: 0, height: 0)

        var context = LiveIssueContext(
            expectedByKey: expectedByKey,
            pendingTeardownKeys: pendingTeardownKeys,
            pendingTeardownIDs: pendingTeardownIDs,
            sessionPhysicalAnchorMaxX: sessionPhysicalAnchorMaxX,
            mirrorMainID: mirrorMainID,
            mainBounds: mainBounds
        )
        for panel in live {
            if let issue = issueForLivePanel(panel, context: &context) {
                out.append(issue)
            }
        }

        for exp in expected where !context.seenKeys.contains(exp.key)
            && !pendingTeardownKeys.contains(exp.key) {
            out.append(.missingExpected(key: exp.key))
        }
        return out
    }

    private struct LiveIssueContext {
        var expectedByKey: [String: ExpectedPanel]
        var pendingTeardownKeys: Set<String>
        var pendingTeardownIDs: Set<UInt32>
        var sessionPhysicalAnchorMaxX: Int
        var mirrorMainID: UInt32
        var mainBounds: DisplayArrangementPolicy.Rect
        var seenKeys: Set<String> = []
    }

    private static func issueForLivePanel(
        _ panel: LiveVirtual,
        context: inout LiveIssueContext
    ) -> Issue? {
        if context.pendingTeardownIDs.contains(panel.displayID)
            || (panel.key.map { context.pendingTeardownKeys.contains($0) } ?? false) {
            let key = panel.key
                ?? context.pendingTeardownKeys.first
                ?? "id-\(panel.displayID)"
            if let panelKey = panel.key {
                context.seenKeys.insert(panelKey)
            }
            return .teardownPending(key: key)
        }
        guard let key = panel.key, let exp = context.expectedByKey[key] else {
            return .orphanVirtual(displayID: panel.displayID)
        }
        context.seenKeys.insert(key)
        let ok = DisplayArrangementPolicy.panelMatchesPlacement(
            placement: exp.placement,
            isActive: panel.isActive,
            isHardwareMirrored: panel.isHardwareMirrored,
            mirrorsDisplayID: panel.mirrorsDisplayID,
            mainDisplayID: context.mirrorMainID,
            panelBounds: panel.bounds,
            mainBounds: context.mainBounds
        )
        if !ok {
            switch exp.placement {
            case .hardwareMirrorOfMain:
                return .mirrorNotHardwareMirrored(key: key)
            case .independentExtend:
                return .extendNotIndependent(key: key)
            }
        }
        if DisplayArrangementPolicy.mirrorPanelIsCursorTrap(
            placement: exp.placement,
            isHardwareMirrored: panel.isHardwareMirrored
                || panel.mirrorsDisplayID == context.mirrorMainID,
            originX: panel.originX,
            sessionPhysicalAnchorMaxX: context.sessionPhysicalAnchorMaxX
        ) {
            return .mirrorNotHardwareMirrored(key: key)
        }
        return nil
    }

    /// True when macOS still lists any virtual we marked for teardown.
    public static func hasPendingTeardown(
        issues: [Issue]
    ) -> Bool {
        issues.contains {
            if case .teardownPending = $0 { return true }
            return false
        }
    }

    /// Actions the host should take after reconcile.
    public enum Action: Equatable, Sendable {
        case rearrange
        case refreshDeviceMenu
        case logInventory
        /// Drop retained CGVirtualDisplay for a live orphan id.
        case releaseOrphan(displayID: UInt32)
        /// Drop every retained virtual still tracked in pendingTeardown.
        case drainPendingTeardowns
    }

    public static func actions(for issues: [Issue]) -> [Action] {
        guard !issues.isEmpty else { return [.refreshDeviceMenu] }
        var out: [Action] = [.logInventory, .refreshDeviceMenu]
        let needsArrange = issues.contains {
            switch $0 {
            case .mirrorNotHardwareMirrored, .extendNotIndependent:
                return true
            case .teardownPending, .orphanVirtual, .missingExpected:
                return false
            }
        }
        if needsArrange { out.insert(.rearrange, at: 0) }
        var releaseIDs = Set<UInt32>()
        var drainPending = false
        for issue in issues {
            switch issue {
            case .orphanVirtual(let id):
                releaseIDs.insert(id)
            case .teardownPending:
                drainPending = true
            case .mirrorNotHardwareMirrored, .extendNotIndependent, .missingExpected:
                break
            }
        }
        if drainPending {
            out.append(.drainPendingTeardowns)
        }
        for id in releaseIDs.sorted() {
            out.append(.releaseOrphan(displayID: id))
        }
        return out
    }
}
