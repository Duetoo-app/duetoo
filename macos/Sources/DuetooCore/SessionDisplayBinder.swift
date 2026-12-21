import Foundation

/// Pure policy: bind sessions to Mirror/Extend sources with refcounted teardown.
public struct SessionDisplayBinder: Equatable, Sendable {
    public enum Effect: Equatable, Sendable {
        case acquireSource(DisplaySourceID, plan: DisplayPlan)
        case upgradeSource(DisplaySourceID, plan: DisplayPlan)
        case releaseSource(DisplaySourceID)
        case requestKeyframe(DisplaySourceID)
        case stopStreamingIfIdle
        case notifyMode(Data, DisplayMode)
    }

    public struct BindResult: Equatable, Sendable {
        public var binding: SessionDisplayBinding?
        public var effects: [Effect]
        public var refusalReason: String?

        public static func refused(_ reason: String) -> BindResult {
            BindResult(binding: nil, effects: [], refusalReason: reason)
        }
    }

    public struct ModeSwitchResult: Equatable, Sendable {
        public var accepted: Bool
        public var effects: [Effect]
        public var refusalReason: String?
    }

    public struct ReleaseResult: Equatable, Sendable {
        public var effects: [Effect]
    }

    private var bindings: [Data: SessionDisplayBinding] = [:]
    /// Refcounts per source among ready (`canReceiveVideo`) consumers.
    private var sourceRefs: [DisplaySourceID: Int] = [:]
    private var sourcePlans: [DisplaySourceID: DisplayPlan] = [:]

    public init() {}

    public var readyReceiverCount: Int {
        bindings.values.filter(\.canReceiveVideo).count
    }

    public var extendCount: Int {
        Set(
            bindings.values
                .filter { $0.mode == .extend && $0.canReceiveVideo }
                .map(\.sourceId)
        ).count
    }

    public func binding(for deviceId: Data) -> SessionDisplayBinding? {
        bindings[deviceId]
    }

    public func allBindings() -> [SessionDisplayBinding] {
        Array(bindings.values)
    }

    public func mirrorCoveringPlan() -> DisplayPlan {
        let mirrorPlans = bindings.values
            .filter { $0.mode == .mirror && $0.canReceiveVideo }
            .map(\.plan)
        return MultiClientDisplayPolicy.covering(
            mirrorPlans: mirrorPlans,
            extendPlansIgnored: []
        )
    }

    public mutating func bind(
        deviceId: Data,
        mode: DisplayMode,
        plan: DisplayPlan,
        canReceiveVideo: Bool
    ) -> BindResult {
        if canReceiveVideo,
           bindings[deviceId] == nil || !(bindings[deviceId]?.canReceiveVideo ?? false),
           !DisplayModePolicy.canAcceptReadyReceiver(currentCount: readyReceiverCount) {
            return .refused(DisplayModePolicy.readyReceiverCapReason)
        }

        if mode == .extend, canReceiveVideo {
            let alreadyExtend = bindings[deviceId]?.mode == .extend
                && (bindings[deviceId]?.canReceiveVideo ?? false)
            if !alreadyExtend {
                let decision = DisplayModePolicy.canSwitchToExtend(
                    currentExtendCount: extendCount
                )
                if !decision.isAllowed {
                    return .refused(
                        decision.refusalReason ?? DisplayModePolicy.extendCapReason
                    )
                }
            }
        }

        // Idempotent rebind (auto-start + onReceiverReady both call bind): never
        // release+reacquire the same source — that races CGVirtualDisplay destroy.
        if let existing = bindings[deviceId],
           existing.mode == mode,
           existing.canReceiveVideo == canReceiveVideo {
            return rebindSameMode(
                existing: existing,
                deviceId: deviceId,
                mode: mode,
                plan: plan,
                canReceiveVideo: canReceiveVideo
            )
        }

        var effects: [Effect] = []
        if let existing = bindings[deviceId] {
            effects.append(contentsOf: releaseEffects(for: existing))
        }

        let sourceId = MirrorEncodePolicy.sourceId(for: deviceId, mode: mode)
        let binding = SessionDisplayBinding(
            deviceId: deviceId,
            mode: mode,
            sourceId: sourceId,
            plan: plan,
            canReceiveVideo: canReceiveVideo
        )
        bindings[deviceId] = binding

        if canReceiveVideo {
            effects.append(contentsOf: acquireEffects(sourceId: sourceId, plan: plan))
            effects.append(.notifyMode(deviceId, mode))
        }
        return BindResult(binding: binding, effects: effects, refusalReason: nil)
    }

    private mutating func rebindSameMode(
        existing: SessionDisplayBinding,
        deviceId: Data,
        mode: DisplayMode,
        plan: DisplayPlan,
        canReceiveVideo: Bool
    ) -> BindResult {
        var updated = existing
        updated.plan = plan
        bindings[deviceId] = updated
        var effects: [Effect] = []
        if canReceiveVideo {
            let sourceId = existing.sourceId
            if mode == .mirror, !MirrorEncodePolicy.perSessionEncode {
                let covering = mirrorCoveringPlan()
                if let current = sourcePlans[sourceId],
                   MultiClientDisplayPolicy.shouldUpgrade(from: current, to: covering) {
                    sourcePlans[sourceId] = covering
                    effects.append(.upgradeSource(sourceId, plan: covering))
                }
                effects.append(.requestKeyframe(sourceId))
            } else {
                if let current = sourcePlans[sourceId],
                   MultiClientDisplayPolicy.shouldUpgrade(from: current, to: plan) {
                    sourcePlans[sourceId] = plan
                    effects.append(.upgradeSource(sourceId, plan: plan))
                }
                effects.append(.requestKeyframe(sourceId))
            }
            effects.append(.notifyMode(deviceId, mode))
        }
        return BindResult(binding: updated, effects: effects, refusalReason: nil)
    }

    public mutating func setMode(
        deviceId: Data,
        to mode: DisplayMode,
        plan: DisplayPlan
    ) -> ModeSwitchResult {
        guard var existing = bindings[deviceId] else {
            return ModeSwitchResult(
                accepted: false,
                effects: [],
                refusalReason: "Device not bound"
            )
        }
        if existing.mode == mode {
            return ModeSwitchResult(accepted: true, effects: [], refusalReason: nil)
        }
        if mode == .extend, existing.canReceiveVideo {
            let decision = DisplayModePolicy.canSwitchToExtend(
                currentExtendCount: extendCount
            )
            if !decision.isAllowed {
                return ModeSwitchResult(
                    accepted: false,
                    effects: [],
                    refusalReason: decision.refusalReason
                )
            }
        }

        var effects = releaseEffects(for: existing)
        let sourceId = MirrorEncodePolicy.sourceId(for: deviceId, mode: mode)
        existing.mode = mode
        existing.sourceId = sourceId
        existing.plan = plan
        bindings[deviceId] = existing
        if existing.canReceiveVideo {
            effects.append(contentsOf: acquireEffects(sourceId: sourceId, plan: plan))
            effects.append(.notifyMode(deviceId, mode))
        }
        return ModeSwitchResult(accepted: true, effects: effects, refusalReason: nil)
    }

    public mutating func release(deviceId: Data) -> ReleaseResult {
        guard let existing = bindings.removeValue(forKey: deviceId) else {
            return ReleaseResult(effects: [])
        }
        var effects = releaseEffects(for: existing)
        if readyReceiverCount == 0 {
            effects.append(.stopStreamingIfIdle)
        }
        return ReleaseResult(effects: effects)
    }

    // MARK: - Refcount helpers

    private mutating func acquireEffects(
        sourceId: DisplaySourceID,
        plan: DisplayPlan
    ) -> [Effect] {
        let previous = sourceRefs[sourceId, default: 0]
        sourceRefs[sourceId] = previous + 1
        var effects: [Effect] = []
        if previous == 0 {
            let acquirePlan: DisplayPlan
            if sourceId == .primaryMirror, !MirrorEncodePolicy.perSessionEncode {
                acquirePlan = mirrorCoveringPlan()
            } else {
                acquirePlan = plan
            }
            sourcePlans[sourceId] = acquirePlan
            effects.append(.acquireSource(sourceId, plan: acquirePlan))
            effects.append(.requestKeyframe(sourceId))
        } else if sourceId == .primaryMirror, !MirrorEncodePolicy.perSessionEncode {
            let covering = mirrorCoveringPlan()
            if let current = sourcePlans[sourceId],
               MultiClientDisplayPolicy.shouldUpgrade(from: current, to: covering) {
                sourcePlans[sourceId] = covering
                effects.append(.upgradeSource(sourceId, plan: covering))
                effects.append(.requestKeyframe(sourceId))
            } else {
                effects.append(.requestKeyframe(sourceId))
            }
        } else {
            effects.append(.requestKeyframe(sourceId))
        }
        return effects
    }

    private mutating func releaseEffects(
        for binding: SessionDisplayBinding
    ) -> [Effect] {
        guard binding.canReceiveVideo else { return [] }
        let sourceId = binding.sourceId
        let previous = sourceRefs[sourceId, default: 0]
        guard previous > 0 else { return [] }
        let next = previous - 1
        if next == 0 {
            sourceRefs.removeValue(forKey: sourceId)
            sourcePlans.removeValue(forKey: sourceId)
            return [.releaseSource(sourceId)]
        }
        sourceRefs[sourceId] = next
        return []
    }
}
