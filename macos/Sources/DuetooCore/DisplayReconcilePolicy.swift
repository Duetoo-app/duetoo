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
        /// Manager key if known (mirror-… / extend-…); nil for orphans.
        public var key: String?

        public init(
            displayID: UInt32,
            serial: UInt32,
            isActive: Bool,
            isHardwareMirrored: Bool,
            originX: Int,
            key: String? = nil
        ) {
            self.displayID = displayID
            self.serial = serial
            self.isActive = isActive
            self.isHardwareMirrored = isHardwareMirrored
            self.originX = originX
            self.key = key
        }
    }

    public static func issues(
        expected: [ExpectedPanel],
        live: [LiveVirtual],
        pendingTeardownKeys: Set<String> = [],
        sessionPhysicalAnchorMaxX: Int = 0
    ) -> [Issue] {
        var out: [Issue] = []
        let expectedByKey = Dictionary(
            uniqueKeysWithValues: expected.map { ($0.key, $0) }
        )
        var seenKeys = Set<String>()

        for panel in live {
            if let key = panel.key, pendingTeardownKeys.contains(key) {
                out.append(.teardownPending(key: key))
                seenKeys.insert(key)
                continue
            }
            guard let key = panel.key, let exp = expectedByKey[key] else {
                out.append(.orphanVirtual(displayID: panel.displayID))
                continue
            }
            seenKeys.insert(key)
            let ok = DisplayArrangementPolicy.panelMatchesPlacement(
                placement: exp.placement,
                isActive: panel.isActive,
                isHardwareMirrored: panel.isHardwareMirrored
            )
            if !ok {
                switch exp.placement {
                case .hardwareMirrorOfMain:
                    out.append(.mirrorNotHardwareMirrored(key: key))
                case .independentExtend:
                    out.append(.extendNotIndependent(key: key))
                }
            } else if DisplayArrangementPolicy.mirrorPanelIsCursorTrap(
                placement: exp.placement,
                isHardwareMirrored: panel.isHardwareMirrored,
                originX: panel.originX,
                sessionPhysicalAnchorMaxX: sessionPhysicalAnchorMaxX
            ) {
                out.append(.mirrorNotHardwareMirrored(key: key))
            }
        }

        for exp in expected where !seenKeys.contains(exp.key)
            && !pendingTeardownKeys.contains(exp.key) {
            out.append(.missingExpected(key: exp.key))
        }
        return out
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
