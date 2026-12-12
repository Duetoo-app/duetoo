import Foundation

/// Schedules repeating timers that keep firing during NSMenu tracking.
///
/// `Timer.scheduledTimer` registers only in `RunLoop.Mode.default`, which
/// pauses while the status-item menu is open (event tracking). Adding the
/// timer to `.common` keeps pairing countdown titles live.
public enum CommonModeTimer {
    /// Run-loop modes that must include `.common` for menu-open refresh.
    public static var requiredModes: [RunLoop.Mode] { [.common] }

    @discardableResult
    public static func scheduleRepeating(
        every interval: TimeInterval,
        on runLoop: RunLoop = .main,
        block: @escaping (Timer) -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true, block: block)
        for mode in requiredModes {
            runLoop.add(timer, forMode: mode)
        }
        return timer
    }
}
