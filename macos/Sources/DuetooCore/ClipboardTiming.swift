import Foundation

/// Tunable timing constants (Spec 022 §2.6). Injected clock drives the engine.
public struct ClipboardTiming: Equatable, Sendable {
    public var pollIntervalMs: Int
    public var debounceMs: Int
    public var maxWaitMs: Int
    public var minSendIntervalMs: Int
    public var inboundPerSecond: Int
    public var inboundBurst: Int
    public var focusReadMinIntervalMs: Int

    public init(
        pollIntervalMs: Int = 500,
        debounceMs: Int = 300,
        maxWaitMs: Int = 2_000,
        minSendIntervalMs: Int = 500,
        inboundPerSecond: Int = 5,
        inboundBurst: Int = 10,
        focusReadMinIntervalMs: Int = 1_000
    ) {
        self.pollIntervalMs = pollIntervalMs
        self.debounceMs = debounceMs
        self.maxWaitMs = maxWaitMs
        self.minSendIntervalMs = minSendIntervalMs
        self.inboundPerSecond = inboundPerSecond
        self.inboundBurst = inboundBurst
        self.focusReadMinIntervalMs = focusReadMinIntervalMs
    }

    public static let defaults = ClipboardTiming()
}
