import Foundation
import Network
import DuetooCore

enum ReceiverDisconnectReason {
    case closed
    case timedOut
}

class NetworkServer {
    private let port: UInt16
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var sessions: [ObjectIdentifier: InboundSession] = [:]
    private var receiverIDs: [ObjectIdentifier: ReceiverID] = [:]
    private var pendingSendStarted: [ObjectIdentifier: UInt64] = [:]
    private var timedOutKeys: Set<ObjectIdentifier> = []
    private let moves = TouchCoalescer()
    private let injectQueue = DispatchQueue(label: "com.dutoo.touch")
    private let queue = DispatchQueue(label: "com.tabletdisplay.network")
    private let queueKey = DispatchSpecificKey<UInt8>()
    private var reverseKeeper: ADBReverseKeeper?
    private var watchdogTimer: DispatchSourceTimer?
    private let sendWatchdog: SendAckWatchdog
    private let monotonic: () -> UInt64

    var onTouchEvent: ((TouchEvent) -> Void)?
    var onNegotiated: ((HelloMessage, HandshakeReply) -> Void)?
    var onReceiverDisconnected: ((ReceiverID, ReceiverDisconnectReason) -> Void)?
    var onReceiverReady: ((ReceiverID) -> Void)?

    init(
        port: UInt16,
        sendWatchdog: SendAckWatchdog = SendAckWatchdog(),
        monotonic: @escaping () -> UInt64 = {
            DispatchTime.now().uptimeNanoseconds
        }
    ) {
        self.port = port
        self.sendWatchdog = sendWatchdog
        self.monotonic = monotonic
        queue.setSpecific(key: queueKey, value: 1)
    }

    deinit { stop() }

    func start() { onQueue { self.startOnQueue() } }
    func stop() { onQueue { self.stopOnQueue() } }

    func disconnectAllClients() {
        onQueue {
            Array(self.connections.values).forEach { $0.cancel() }
        }
    }

    func broadcast(videoData: Data) {
        queue.async { [weak self] in
            self?.broadcastOnQueue(videoData)
        }
    }

    private func onQueue(_ work: @escaping () -> Void) {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            work()
        } else {
            queue.sync(execute: work)
        }
    }

    private func startOnQueue() {
        do {
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = 3
            tcp.keepaliveInterval = 2
            tcp.keepaliveCount = 3
            tcp.connectionDropTime = 10
            let params = NWParameters(tls: nil, tcp: tcp)
            params.allowLocalEndpointReuse = true
            params.acceptLocalOnly = false
            params.includePeerToPeer = true

            listener = try NWListener(using: params, on: NWEndpoint.Port(integerLiteral: port))
            listener?.service = NWListener.Service(name: "Duetoo", type: "_duetoo._tcp")
            listener?.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection)
            }
            listener?.stateUpdateHandler = { state in
                print("Server state: \(state)")
            }
            listener?.start(queue: queue)
            print("Starting server on port \(port)...")
            let keeper = ADBReverseKeeper(port: port, queue: queue)
            keeper.start()
            reverseKeeper = keeper
            startSendWatchdog()
        } catch {
            print("Failed to start server: \(error)")
        }
    }

    private func stopOnQueue() {
        reverseKeeper?.stop()
        reverseKeeper = nil
        watchdogTimer?.cancel()
        watchdogTimer = nil
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        sessions.removeAll()
        receiverIDs.removeAll()
        pendingSendStarted.removeAll()
        timedOutKeys.removeAll()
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
                self.receiverIDs[key] = UUID().uuidString
                self.startReceiving(connection)
            case .failed(let error):
                print("Connection failed: \(error)")
                connection.cancel()
                self.drop(connection, reason: .closed)
            case .cancelled:
                self.drop(connection, reason: .closed)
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
                connection.cancel()
                return
            }
            self.startReceiving(connection)
        }
    }

    private func drop(_ connection: NWConnection, reason: ReceiverDisconnectReason) {
        let key = ObjectIdentifier(connection)
        let wasReady = sessions[key]?.isReady == true
        let receiverID = receiverIDs[key]
        let effective: ReceiverDisconnectReason =
            timedOutKeys.contains(key) ? .timedOut : reason
        connections.removeValue(forKey: key)
        sessions.removeValue(forKey: key)
        receiverIDs.removeValue(forKey: key)
        pendingSendStarted.removeValue(forKey: key)
        timedOutKeys.remove(key)
        if wasReady, let receiverID {
            let callback = onReceiverDisconnected
            DispatchQueue.main.async { callback?(receiverID, effective) }
        }
    }

    private func handleReceivedData(_ data: Data, on connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        guard let session = sessions[key] else { return }
        let becameReady = !session.isReady
        let result = session.receive(data)
        if let reply = result.reply {
            connection.send(content: reply, completion: .contentProcessed { [weak self, weak connection] error in
                if let error = error {
                    print("Handshake send error: \(error)")
                    connection?.cancel()
                    if let self, let connection {
                        self.queue.async { self.drop(connection, reason: .closed) }
                    }
                }
            })
        }
        if let negotiated = result.negotiated {
            let negotiatedCallback = onNegotiated
            DispatchQueue.main.async {
                negotiatedCallback?(negotiated.0, negotiated.1)
            }
            if case .ack = negotiated.1, becameReady, session.isReady,
               let receiverID = receiverIDs[key] {
                let ready = onReceiverReady
                DispatchQueue.main.async { ready?(receiverID) }
            }
        }
        if !result.touches.isEmpty {
            moves.add(result.touches)
            // Snapshot on the network queue so a concurrent nil from main
            // cannot race the inject hop.
            let touch = onTouchEvent
            injectQueue.async { [weak self] in
                guard let self = self else { return }
                let events = self.moves.drain()
                DispatchQueue.main.async {
                    for event in events { touch?(event) }
                }
            }
        }
    }

    private func broadcastOnQueue(_ videoData: Data) {
        var packet = Data()
        let magic: UInt32 = 0x56494446
        withUnsafeBytes(of: magic.bigEndian) { packet.append(contentsOf: $0) }
        let size = UInt32(videoData.count)
        withUnsafeBytes(of: size.bigEndian) { packet.append(contentsOf: $0) }
        packet.append(videoData)

        let now = monotonic()
        for (key, connection) in Array(connections) {
            if let started = pendingSendStarted[key],
               sendWatchdog.isTimedOut(startedAt: started, now: now) {
                cancelForSendTimeout(key: key, connection: connection)
                continue
            }
            if pendingSendStarted[key] == nil {
                pendingSendStarted[key] = now
            }
            connection.send(
                content: packet,
                completion: .contentProcessed { [weak self, weak connection] error in
                    guard let self = self else { return }
                    self.queue.async {
                        guard let connection = connection else { return }
                        let key = ObjectIdentifier(connection)
                        self.pendingSendStarted.removeValue(forKey: key)
                        if error != nil {
                            print("Send error: \(String(describing: error))")
                            connection.cancel()
                        }
                    }
                }
            )
        }
    }

    private func startSendWatchdog() {
        watchdogTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in self?.checkPendingSends() }
        watchdogTimer = timer
        timer.resume()
    }

    private func checkPendingSends() {
        let now = monotonic()
        for (key, started) in pendingSendStarted {
            guard sendWatchdog.isTimedOut(startedAt: started, now: now),
                  let connection = connections[key] else { continue }
            cancelForSendTimeout(key: key, connection: connection)
        }
    }

    private func cancelForSendTimeout(key: ObjectIdentifier, connection: NWConnection) {
        print("Send ack watchdog timed out; dropping connection")
        timedOutKeys.insert(key)
        pendingSendStarted.removeValue(forKey: key)
        connection.cancel()
    }
}
