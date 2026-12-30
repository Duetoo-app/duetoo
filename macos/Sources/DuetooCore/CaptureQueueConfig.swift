import Foundation

/// Named capture/encode constants for Spec 013 (Decisions 1–3, 5).
///
/// Kept pure so adapters read one source of truth and unit tests lock the
/// approved defaults (queueDepth 2, dedicated queue label, latency budgets).
public enum CaptureQueueConfig {
    /// ScreenCaptureKit `queueDepth` (Decision 3). Was 3; now 2 (~33 ms @ 60 Hz).
    public static let queueDepth = 2

    /// Target capture/encode frame rate.
    public static let targetFrameRate = 60

    /// Dedicated sample-handler queue label — never `DispatchQueue.main`.
    public static let sampleHandlerQueueLabel = "com.duetoo.capture"

    /// Decision 1 — baseline (no HDMI) median / p95 end-to-end latency (ms).
    public static let baselineMedianMs = 80
    public static let baselineP95Ms = 120

    /// Decision 1 — with HDMI attached median / p95 end-to-end latency (ms).
    public static let hdmiMedianMs = 100
    public static let hdmiP95Ms = 150

    /// Decision 1 — minimum average host capture+encode fps over 10 s.
    public static let minimumAverageFps = 55

    /// UserDefaults key that enables the latency probe (Decision 5).
    public static let latencyProbeUserDefaultsKey = "duetoo.latencyProbe"

    /// Alert copy when hot-plug invalidates the virtual display bind.
    public static let hotPlugStopMessage =
        "Display setup changed — start streaming again"
}
