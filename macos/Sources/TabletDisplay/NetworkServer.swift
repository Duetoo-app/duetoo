import Foundation
import Network
import DuetooCore

class NetworkServer {
    private let port: UInt16
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var sessions: [ObjectIdentifier: InboundSession] = [:]
    private let queue = DispatchQueue(label: "com.tabletdisplay.network")
    
    var onTouchEvent: ((TouchEvent) -> Void)?
    var onNegotiated: ((HelloMessage, HandshakeReply) -> Void)?
    
    init(port: UInt16) {
        self.port = port
    }
    
    deinit {
        stop()
    }
    
    func start() {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.acceptLocalOnly = false // Listen on all interfaces, not just localhost
            params.includePeerToPeer = true // Enable peer-to-peer
            
            listener = try NWListener(using: params, on: NWEndpoint.Port(integerLiteral: port))
            
            // Advertise via Bonjour
            listener?.service = NWListener.Service(
                name: "Duetoo",
                type: "_duetoo._tcp"
            )
            
            listener?.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection)
            }
            
            listener?.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                print("Server state: \(state)")
                switch state {
                case .ready:
                    if let port = self.listener?.port {
                        print("✅ Server listening on port \(port) (all interfaces)")
                        print("✅ Bonjour service: Duetoo (_duetoo._tcp)")
                    }
                case .failed(let error):
                    print("❌ Server failed: \(error)")
                case .cancelled:
                    print("Server cancelled")
                default:
                    break
                }
            }
            
            listener?.start(queue: queue)
            print("Starting server on port \(port)...")
            
            // Also try to setup USB forwarding via adb
            setupUSBForwarding()
        } catch {
            print("Failed to start server: \(error)")
        }
    }
    
    func stop() {
        listener?.cancel()
        listener = nil
        
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        sessions.removeAll()
        
        print("Server stopped")
    }
    
    private func handleNewConnection(_ connection: NWConnection) {
        print("New connection from \(connection.endpoint)")
        
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self = self, let connection = connection else { return }
            
            switch state {
            case .ready:
                let key = ObjectIdentifier(connection)
                self.connections[key] = connection
                self.sessions[key] = InboundSession()
                self.startReceiving(connection)
                
            case .failed(let error):
                print("Connection failed: \(error)")
                self.drop(connection)
                
            case .cancelled:
                self.drop(connection)
                
            default:
                break
            }
        }
        
        connection.start(queue: queue)
    }
    
    private func startReceiving(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak connection] data, _, isComplete, error in
            guard let self = self, let connection = connection else { return }
            
            if let data = data, !data.isEmpty {
                self.handleReceivedData(data, on: connection)
            }
            
            if let error = error {
                print("Receive error: \(error)")
                connection.cancel()
                return
            }
            
            if !isComplete {
                self.startReceiving(connection)
            }
        }
    }
    
    private func drop(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connections.removeValue(forKey: key)
        sessions.removeValue(forKey: key)
    }
    
    private func handleReceivedData(_ data: Data, on connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        guard let session = sessions[key] else { return }
        let result = session.receive(data)
        if let reply = result.reply {
            connection.send(content: reply, completion: .contentProcessed { error in
                if let error = error {
                    print("Handshake send error: \(error)")
                }
            })
        }
        if let negotiated = result.negotiated {
            onNegotiated?(negotiated.0, negotiated.1)
        }
        for event in result.touches {
            DuetooLog.log("touch type=\(event.type) x=\(String(format: "%.3f", event.x)) y=\(String(format: "%.3f", event.y))")
            onTouchEvent?(event)
        }
    }
    
    func broadcast(videoData: Data) {
        // Frame format: Magic (4 bytes) | Size (4 bytes) | Data
        var packet = Data()
        
        // Magic number to identify video frames
        let magic: UInt32 = 0x56494446 // "VIDF"
        withUnsafeBytes(of: magic.bigEndian) { packet.append(contentsOf: $0) }
        
        // Frame size
        let size = UInt32(videoData.count)
        withUnsafeBytes(of: size.bigEndian) { packet.append(contentsOf: $0) }
        
        // Frame data
        packet.append(videoData)
        
        // Send to all connected clients
        connections.values.forEach { connection in
            connection.send(
                content: packet,
                completion: .contentProcessed { error in
                    if let error = error {
                        print("Send error: \(error)")
                    }
                }
            )
        }
    }
    
    private func setupUSBForwarding() {
        // Try to setup adb reverse for USB connectivity (adb may live in several places)
        let candidates = [
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb"
        ]
        guard let adbPath = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            print("adb not found; skipping USB forwarding")
            return
        }
        let reverseTask = Process()
        reverseTask.executableURL = URL(fileURLWithPath: adbPath)
        reverseTask.arguments = ["reverse", "tcp:\(port)", "tcp:\(port)"]
        do {
            try reverseTask.run()
            print("USB forwarding setup via adb reverse")
        } catch {
            print("Could not setup USB forwarding: \(error)")
        }
    }
}
