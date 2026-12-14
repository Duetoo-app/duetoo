import Foundation

/// Chooses one virtual-display / encode size for all connected clients.
///
/// Spec 012 multi-viewer uses a single capture pipeline (Spec 013 may add
/// per-session encode later). Until then: size for the **largest** client so
/// a MatePad is never fed a phone-sized upscaled stream.
public enum MultiClientDisplayPolicy {
    public static func covering(_ plans: [DisplayPlan]) -> DisplayPlan {
        guard var best = plans.first else { return .fallback }
        for plan in plans.dropFirst() where pixels(plan) > pixels(best) {
            best = plan
        }
        return best
    }

    public static func plan(coveringHellos hellos: [HelloMessage]) -> DisplayPlan {
        covering(hellos.map {
            DisplayPlan.matching(widthPx: $0.widthPx, heightPx: $0.heightPx)
        })
    }

    /// Upgrade capture when a newly ready client needs more pixels.
    /// Never shrink while others may still be watching.
    public static func shouldUpgrade(from current: DisplayPlan, to required: DisplayPlan) -> Bool {
        pixels(required) > pixels(current)
    }

    private static func pixels(_ plan: DisplayPlan) -> Int {
        plan.pixelWidth * plan.pixelHeight
    }
}
