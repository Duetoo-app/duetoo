import Foundation

/// Named pipeline stages for Spec 013 latency instrumentation.
public enum LatencyStage: String, Equatable, CaseIterable {
    case captureToEncode
    case encodeToSend
}

/// Opaque token for a started interval; invalid when the probe is disabled.
public struct LatencyIntervalToken: Equatable {
    public let stage: LatencyStage
    public let startMs: Double
    public let isValid: Bool
}

/// Sliding-window percentile snapshot for one stage.
public struct LatencyStageStats: Equatable {
    public let p50: Double
    public let p95: Double

    public init(p50: Double, p95: Double) {
        self.p50 = p50
        self.p95 = p95
    }
}

/// Pure latency histogram with an injectable clock (Spec 013 Decision 5).
///
/// Disabled probes record nothing and add no meaningful work beyond a bool
/// check. Percentiles use nearest-rank on the current window.
public struct LatencyProbe {
    public var isEnabled: Bool
    public let windowSize: Int
    private let nowMs: () -> Double
    private var samples: [LatencyStage: [Double]] = [:]

    public init(
        enabled: Bool,
        windowSize: Int = 600,
        nowMs: @escaping () -> Double = {
            Date().timeIntervalSince1970 * 1000
        }
    ) {
        self.isEnabled = enabled
        self.windowSize = max(1, windowSize)
        self.nowMs = nowMs
    }

    public mutating func record(stage: LatencyStage, durationMs: Double) {
        guard isEnabled else { return }
        var bucket = samples[stage] ?? []
        bucket.append(durationMs)
        if bucket.count > windowSize {
            bucket.removeFirst(bucket.count - windowSize)
        }
        samples[stage] = bucket
    }

    public func beginInterval(stage: LatencyStage) -> LatencyIntervalToken {
        guard isEnabled else {
            return LatencyIntervalToken(stage: stage, startMs: 0, isValid: false)
        }
        return LatencyIntervalToken(
            stage: stage,
            startMs: nowMs(),
            isValid: true
        )
    }

    public mutating func endInterval(_ token: LatencyIntervalToken) {
        guard isEnabled, token.isValid else { return }
        let duration = nowMs() - token.startMs
        record(stage: token.stage, durationMs: duration)
    }

    public func sampleCount(stage: LatencyStage) -> Int {
        samples[stage]?.count ?? 0
    }

    public func percentile(_ fraction: Double, stage: LatencyStage) -> Double? {
        guard let bucket = samples[stage], !bucket.isEmpty else { return nil }
        let clamped = min(1, max(0, fraction))
        let sorted = bucket.sorted()
        let rank = Int(ceil(clamped * Double(sorted.count))) - 1
        let index = min(sorted.count - 1, max(0, rank))
        return sorted[index]
    }

    public func snapshot() -> [LatencyStage: LatencyStageStats] {
        var result: [LatencyStage: LatencyStageStats] = [:]
        for stage in LatencyStage.allCases {
            guard let p50 = percentile(0.5, stage: stage),
                  let p95 = percentile(0.95, stage: stage) else {
                continue
            }
            result[stage] = LatencyStageStats(p50: p50, p95: p95)
        }
        return result
    }
}
