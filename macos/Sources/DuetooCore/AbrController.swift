import Foundation

/// Adaptive bitrate controller (Spec 016 Decision 3 / Phase B).
///
/// Host-local only: steps down on backpressure / send stress, recovers slowly
/// when healthy. Does not touch Spec 015 AEAD framing.
public struct AbrController: Equatable, Sendable {
    public var currentBps: Int
    public var targetBps: Int
    public var floorBps: Int
    public var ceilBps: Int

    /// Nanoseconds of continuous healthy time before a step-up.
    public static let recoverIntervalNs: UInt64 = 3_000_000_000
    public static let stepDownFraction = 0.80
    public static let stepUpFraction = 1.10

    private var healthySinceNs: UInt64?
    private var lastStepDownAtNs: UInt64 = 0

    public init(
        targetBps: Int,
        floorBps: Int,
        ceilBps: Int
    ) {
        let clamped = min(ceilBps, max(floorBps, targetBps))
        self.targetBps = clamped
        self.floorBps = floorBps
        self.ceilBps = ceilBps
        self.currentBps = clamped
    }

    public static func make(
        pixelWidth: Int,
        pixelHeight: Int,
        fps: Int,
        preset: QualityPreset,
        link: LinkKind,
        codec: StreamCodec = .avc
    ) -> AbrController {
        let target = BitratePlan.targetBps(
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            fps: fps,
            preset: preset,
            link: link,
            codec: codec
        )
        return AbrController(
            targetBps: target,
            floorBps: link.absoluteFloorBps,
            ceilBps: min(link.absoluteCeilBps, target)
        )
    }

    /// Call when Spec 013 backpressure drops frames or send-ack watchdog stresses.
    public mutating func stepDown(nowNs: UInt64) {
        let next = max(
            floorBps,
            Int((Double(currentBps) * Self.stepDownFraction).rounded())
        )
        currentBps = next
        healthySinceNs = nil
        lastStepDownAtNs = nowNs
    }

    /// Call on a healthy tick (no pending drop / no send timeout).
    public mutating func onHealthy(nowNs: UInt64) {
        if healthySinceNs == nil {
            healthySinceNs = nowNs
            return
        }
        guard let since = healthySinceNs,
              nowNs &- since >= Self.recoverIntervalNs else {
            return
        }
        stepUp()
        healthySinceNs = nowNs
    }

    /// Mark unhealthy without stepping (e.g. brief blip).
    public mutating func markUnhealthy() {
        healthySinceNs = nil
    }

    private mutating func stepUp() {
        let next = min(
            ceilBps,
            Int((Double(currentBps) * Self.stepUpFraction).rounded())
        )
        currentBps = max(floorBps, next)
    }
}
