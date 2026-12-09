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
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.acceptLocalOnly = false
            params.includePeerToPeer = true
            
            // Setup Bonjour service with specific port
            let service = NWListener.Service(
                name: "MateLink Display",
                type: "_tabletdisplay._tcp",
                domain: nil,
                txtRecord: nil
            )
            
            // Create listener on the actual port we're using
            listener = try NWListener(using: params, on: NWEndpoint.Port(integerLiteral: port))
            listener?.service = service
            
            listener?.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    if let port = self.listener?.port {
                        print("✅ Bonjour advertising MateLink on port \(port)")
                    }
                case .failed(let error):
                    print("❌ Bonjour failed: \(error)")
                default:
                    break
                }
            }
            
            listener?.newConnectionHandler = { _ in
                // Discovery listener doesn't handle connections
                // The actual NetworkServer handles connections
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
