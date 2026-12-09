import Foundation
import Network

class NetworkServer {
    private let port: UInt16
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let queue = DispatchQueue(label: "com.tabletdisplay.network")
    
    var onTouchEvent: ((TouchEvent) -> Void)?
    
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
        
        print("Server stopped")
    }
    
    private func handleNewConnection(_ connection: NWConnection) {
        print("New connection from \(connection.endpoint)")
        
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self = self, let connection = connection else { return }
            
            switch state {
            case .ready:
                self.connections[ObjectIdentifier(connection)] = connection
                self.startReceiving(connection)
                
            case .failed(let error):
                print("Connection failed: \(error)")
                self.connections.removeValue(forKey: ObjectIdentifier(connection))
                
            case .cancelled:
                self.connections.removeValue(forKey: ObjectIdentifier(connection))
                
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
                self.handleReceivedData(data)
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
    
    private func handleReceivedData(_ data: Data) {
        // Parse touch event
        // Format: Type (1 byte) | X (4 bytes float) | Y (4 bytes float) | Pressure (4 bytes float, optional)
        guard data.count >= 9 else { return }
        
        let type = data[0]
        
        var x: Float = 0
        var y: Float = 0
        
        data.withUnsafeBytes { ptr in
            if let baseAddress = ptr.baseAddress {
                x = baseAddress.load(fromByteOffset: 1, as: Float.self)
                y = baseAddress.load(fromByteOffset: 5, as: Float.self)
            }
        }
        
        var pressure: Float = 1.0
        if data.count >= 13 {
            data.withUnsafeBytes { ptr in
                if let baseAddress = ptr.baseAddress {
                    pressure = baseAddress.load(fromByteOffset: 9, as: Float.self)
                }
            }
        }
        
        let eventType: TouchEvent.EventType
        switch type {
        case 0: eventType = .down
        case 1: eventType = .move
        case 2: eventType = .up
        case 3: eventType = .scroll
        default: return
        }
        
        // Validate coordinates are in valid range (0-1)
        guard x >= 0 && x <= 1 && y >= 0 && y <= 1 else {
            print("⚠️ Invalid touch coordinates: x=\(x), y=\(y) - ignoring")
            return
        }
        
        let event = TouchEvent(
            type: eventType,
            x: Double(x),
            y: Double(y),
            pressure: Double(pressure)
        )
        
        print("📨 Received touch: type=\(type) x=\(String(format: "%.3f", x)) y=\(String(format: "%.3f", y))")
        
        onTouchEvent?(event)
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

struct TouchEvent {
    enum EventType {
        case down
        case move
        case up
        case scroll
    }
    
    let type: EventType
    let x: Double
    let y: Double
    let pressure: Double
}
