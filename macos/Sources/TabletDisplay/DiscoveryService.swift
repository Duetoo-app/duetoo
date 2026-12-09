import Foundation
import Network

class DiscoveryService {
    private let port: UInt16
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.tabletdisplay.discovery")
    
    init(port: UInt16) {
        self.port = port
    }
    
    deinit {
        stop()
    }
    
    func start() {
        do {
            // Create Bonjour service parameters
            let tcpOptions = NWProtocolTCP.Options()
            let params = NWParameters(tls: nil, tcp: tcpOptions)
            
            // Setup Bonjour service
            params.includePeerToPeer = true
            
            let service = NWListener.Service(
                name: "Tablet Display",
                type: "_tabletdisplay._tcp"
            )
            
            listener = try NWListener(service: service, using: params)
            
            listener?.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    print("Bonjour service started: \(service.name)")
                case .failed(let error):
                    print("Bonjour service failed: \(error)")
                default:
                    break
                }
            }
            
            listener?.newConnectionHandler = { _ in
                // We don't accept connections here, just advertise
            }
            
            listener?.start(queue: queue)
        } catch {
            print("Failed to start discovery service: \(error)")
        }
    }
    
    func stop() {
        listener?.cancel()
        listener = nil
        print("Bonjour service stopped")
    }
}
