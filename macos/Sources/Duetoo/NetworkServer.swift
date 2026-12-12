import Foundation
import Network
import DuetooCore

class NetworkServer {
    private let port: UInt16
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var sessions: [ObjectIdentifier: InboundSession] = [:]
    private var receiverIDs: [ObjectIdentifier: ReceiverID] = [:]
    private let moves = TouchCoalescer()
    private let injectQueue = DispatchQueue(label: "com.dutoo.touch")
    private let queue = DispatchQueue(label: "com.tabletdisplay.network")
    private var reverseTimer: DispatchSourceTimer?
    private var reverseTask: Process?

    var onTouchEvent: ((TouchEvent) -> Void)?
    var onNegotiated: ((HelloMessage, HandshakeReply) -> Void)?
    /// Fired when a handshake-ready receiver socket is dropped.
    var onReceiverDisconnected: ((ReceiverID) -> Void)?
    /// Fired when a HELLO is accepted (ACK). Id matches disconnect callbacks.
    var onReceiverReady: ((ReceiverID) -> Void)?

    init(port: UInt16) {
        self.port = port
    }

    deinit {
        stop()
    }

    func start() {
        do {
            // noDelay keeps 13-byte touch packets from waiting on Nagle
            // while video frames fill the other direction of this socket.
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true
            // Silent drops (kill / Wi-Fi loss): detect within ~10s.
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = 3
            tcp.keepaliveInterval = 2
            tcp.keepaliveCount = 3
            let params = NWParameters(tls: nil, tcp: tcp)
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

            // adb reverse has to be in place before the tablet dials localhost.
            // Retry so a cable plugged in after launch still gets a tunnel.
            startReverseRefresh()
        } catch {
            print("Failed to start server: \(error)")
        }
    }

    func stop() {
        reverseTimer?.cancel()
        reverseTimer = nil
        listener?.cancel()
        listener = nil

        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        sessions.removeAll()
        receiverIDs.removeAll()

        print("Server stopped")
    }

    /// Cancels every client socket but keeps the listener / Bonjour up.
    func disconnectAllClients() {
        let active = Array(connections.values)
        active.forEach { $0.cancel() }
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
                self.receiverIDs[key] = UUID().uuidString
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

            if isComplete {
                // Graceful peer close (Android exit / disconnect).
                connection.cancel()
                return
            }

            self.startReceiving(connection)
        }
    }

    private func drop(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        let wasReady = sessions[key]?.isReady == true
        let receiverID = receiverIDs[key]
        connections.removeValue(forKey: key)
        sessions.removeValue(forKey: key)
        receiverIDs.removeValue(forKey: key)
        if wasReady, let receiverID {
            onReceiverDisconnected?(receiverID)
        }
    }

    private func handleReceivedData(_ data: Data, on connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        guard let session = sessions[key] else { return }
        let becameReady = !session.isReady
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
            if case .ack = negotiated.1, becameReady, session.isReady,
               let receiverID = receiverIDs[key] {
                onReceiverReady?(receiverID)
            }
        }
        if !result.touches.isEmpty {
            moves.add(result.touches)
            injectQueue.async { [weak self] in
                guard let self = self else { return }
                for event in self.moves.drain() {
                    self.onTouchEvent?(event)
                }
            }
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
                completion: .contentProcessed { [weak connection] error in
                    if let error = error {
                        print("Send error: \(error)")
                        // cancel → .cancelled → drop (and disconnect callback if ready)
                        connection?.cancel()
                    }
                }
            )
        }
    }

    private func startReverseRefresh() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2)
        timer.setEventHandler { [weak self] in
            self?.setupUSBForwarding()
        }
        reverseTimer = timer
        timer.resume()
    }

    private func setupUSBForwarding() {
        if reverseTask?.isRunning == true { return }
        let candidates = [
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb"
        ]
        guard let adbPath = candidates.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else {
            return
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: adbPath)
        task.arguments = ["reverse", "tcp:\(port)", "tcp:\(port)"]
        do {
            try task.run()
            reverseTask = task
        } catch {
            print("Could not setup USB forwarding: \(error)")
        }
    }
}
