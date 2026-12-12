import Foundation
import Darwin

enum HostSignals {
    /// Installs SIGTERM/SIGINT DispatchSources that invoke `onSignal` on main.
    static func installTerminateHandlers(
        onSignal: @escaping () -> Void
    ) -> [DispatchSourceSignal] {
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        var sources: [DispatchSourceSignal] = []
        for sig in [SIGTERM, SIGINT] {
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler(handler: onSignal)
            source.resume()
            sources.append(source)
        }
        return sources
    }
}
