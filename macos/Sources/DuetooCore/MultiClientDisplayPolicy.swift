import Foundation

/// Chooses one virtual-display / encode size for Mirror clients.
///
/// Spec 012 multi-viewer used a single capture pipeline. Spec 014 keeps that
/// rule for the **Mirror cohort** only; Extend peers use their own plan and
/// must not inflate Mirror covering.
public enum MultiClientDisplayPolicy {
    public static func covering(_ plans: [DisplayPlan]) -> DisplayPlan {
        guard var best = plans.first else { return .fallback }
        for plan in plans.dropFirst() where pixels(plan) > pixels(best) {
            best = plan
        }
        return best
    }

    /// Mirror-only covering; `extendPlansIgnored` is accepted for call-site
    /// clarity and intentionally unused.
    public static func covering(
        mirrorPlans: [DisplayPlan],
        extendPlansIgnored: [DisplayPlan]
    ) -> DisplayPlan {
        _ = extendPlansIgnored
        return covering(mirrorPlans)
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
