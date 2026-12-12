import Foundation
import Darwin

enum HostSignals {
    /// SIGTERM/SIGINT on a **global** queue — never call `NSApp.terminate`
    /// from here (nested runloop starves MainActor Tasks).
    static func installTerminateHandlers(
        onSignal: @escaping () -> Void
    ) -> [DispatchSourceSignal] {
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        let queue = DispatchQueue(
            label: "com.dutoo.host-signals",
            qos: .userInitiated
        )
        var sources: [DispatchSourceSignal] = []
        for sig in [SIGTERM, SIGINT] {
            let source = DispatchSource.makeSignalSource(signal: sig, queue: queue)
            source.setEventHandler(handler: onSignal)
            source.resume()
            sources.append(source)
        }
        return sources
    }
}
