import Foundation

/// Pure gate for screen-parameter reconcile (Bean #14 cheap fix).
///
/// Only while streaming, and not more often than `minInterval`, so System
/// Settings churn does not thrash CGDisplayConfiguration while idle.
public enum DisplayReconcileSchedule {
    public static let minInterval: TimeInterval = 0.35

    /// CGConfigureOption.forSession raw value (keeps CoreGraphics out of Core).
    public static let forSessionRaw: UInt32 = 1
    /// CGConfigureOption.permanently raw value.
    public static let permanentlyRaw: UInt32 = 2

    /// Prefer session-scoped display configs (do not persist pins across reboot).
    public static let preferredConfigureOptionRaw: UInt32 = forSessionRaw

    public static func shouldRun(
        isStreaming: Bool,
        now: Date,
        lastRanAt: Date?,
        minInterval: TimeInterval = minInterval
    ) -> Bool {
        guard isStreaming else { return false }
        guard let lastRanAt else { return true }
        return now.timeIntervalSince(lastRanAt) >= minInterval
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
        return out
    }
}
