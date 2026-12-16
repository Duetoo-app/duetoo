import Foundation

/// Guards async pipeline work that resumes after `await capture.stopCapture()`
/// (source upgrade, capture restart) — Spec 019 BUG-4.
///
/// The hub bumps its epoch in `stopAll()`. Work that started in an older
/// epoch must not create or remove anything: the teardown already owns the
/// virtual displays, and a new session may have re-bound the same source id.
public enum PipelineUpgradeGuard {
    /// True when the resumed work may acquire/start the source again.
    /// `sourceAlreadyRunning` covers a release + re-bind of the same source
    /// inside one epoch, where a new pipeline already owns it.
    public static func shouldReacquire(
        epochAtStart: Int,
        currentEpoch: Int,
        sourceStillBound: Bool,
        sourceAlreadyRunning: Bool = false
    ) -> Bool {
        epochAtStart == currentEpoch && sourceStillBound
            && !sourceAlreadyRunning
    }

    /// True when the resumed work may remove the source's old virtual display.
    /// After a teardown (epoch changed) the key may belong to a new session.
    public static func shouldRemoveOldDisplay(
        epochAtStart: Int,
        currentEpoch: Int,
        oldDisplayStillCurrent: Bool = true
    ) -> Bool {
        epochAtStart == currentEpoch && oldDisplayStillCurrent
    }
}
