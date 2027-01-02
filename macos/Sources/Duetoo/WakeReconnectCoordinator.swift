import Combine
import Darwin
import DuetooCore
import DuetooCrypto
import Foundation

/// Spec 060 — Desktop Wake & Reconnect Coordinator (LAN Signed UDP + USB ADB Fast-Path).
/// Runs on macOS today using the platform-agnostic `duetoo-wake/v1` protocol.
@MainActor
final class WakeReconnectCoordinator: ObservableObject {
    @Published private(set) var statesByDevice: [Data: WakeReconnectState] = [:]

    private let crypto = CryptoKitPairingProvider()
    private var timersByDevice: [Data: [Task<Void, Never>]] = [:]
    private var requestToDevice: [String: Data] = [:]
    private var udpSocketFd: Int32 = -1
    private var replyPort: UInt16 = 0
    private var receiveSource: DispatchSourceRead?
    private let socketQueue = DispatchQueue(label: "com.duetoo.wake-udp", qos: .userInitiated)

    deinit {
        if udpSocketFd >= 0 {
            Darwin.close(udpSocketFd)
        }
    }

    func state(for deviceId: Data) -> WakeReconnectState {
        statesByDevice[deviceId] ?? .idle
    }

    func reconnect(
        deviceId: Data,
        requestedMode: WakeRequestedMode = .companion,
        hostPort: UInt16 = 7100
    ) {
        let current = state(for: deviceId)
        guard !current.isInFlight else { return }

        guard ensureUdpSocketReady() else {
            statesByDevice[deviceId] = .unreachable
            return
        }

        let loaded = HostIdentityStore.loadOrCreate(
            crypto: crypto,
            hostName: HostSupport.computerName()
        )
        let hostIp = HostSupport.localIPAddress() ?? "127.0.0.1"
        let requestId = UUID().uuidString.lowercased()

        guard let packet = try? WakeRequestPacket.signed(
            crypto: crypto,
            hostPrivateKey: loaded.0.privateKey,
            hostPublicKey: loaded.0.publicKey,
            hostName: loaded.0.hostName,
            hostOs: .macos,
            hostIp: hostIp,
            hostPort: hostPort,
            replyPort: replyPort,
            targetDeviceId: deviceId,
            requestedMode: requestedMode,
            requestId: requestId
        ),
              let packetBytes = try? packet.encodedJSON()
        else {
            statesByDevice[deviceId] = .unreachable
            return
        }

        cancelTimers(for: deviceId)
        requestToDevice[requestId] = deviceId
        applyEvent(.start(requestId: requestId), for: deviceId)
        scheduleWakeTasks(
            deviceId: deviceId,
            requestId: requestId,
            packetBytes: packetBytes,
            hostPort: hostPort
        )
    }

    private func scheduleWakeTasks(
        deviceId: Data,
        requestId: String,
        packetBytes: Data,
        hostPort: UInt16
    ) {
        var tasks: [Task<Void, Never>] = []
        for delay in WakeProtocolConstants.retryDelaysSeconds {
            let task = Task { [weak self] in
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                }
                guard !Task.isCancelled, let self else { return }
                guard case .searching(let activeId) = self.state(for: deviceId),
                      activeId == requestId
                else { return }
                self.sendUdpBroadcast(packetBytes)
            }
            tasks.append(task)
        }

        let payloadB64 = WakeRequestPacket.base64UrlEncode(packetBytes)
        let usbTask = Task.detached(priority: .userInitiated) { [weak self] in
            let outcome = Self.tryUsbAdbWake(payloadB64: payloadB64, hostPort: hostPort)
            switch outcome {
            case .sent:
                await MainActor.run { [weak self] in
                    self?.applyEvent(
                        .receivedAck(requestId: requestId, autoApproved: false),
                        for: deviceId
                    )
                }
            case .appNotInstalled:
                await MainActor.run { [weak self] in
                    self?.applyEvent(.usbAppNotInstalled(requestId: requestId), for: deviceId)
                }
            case .noUsbDevice:
                break
            }
        }
        tasks.append(usbTask)

        let ackTimeoutTask = Task { [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(WakeProtocolConstants.ackTimeoutSeconds * 1_000_000_000)
            )
            guard !Task.isCancelled, let self else { return }
            self.applyEvent(.ackTimedOut(requestId: requestId), for: deviceId)
        }
        tasks.append(ackTimeoutTask)
        timersByDevice[deviceId] = tasks
    }

    func cancel(deviceId: Data) {
        cancelTimers(for: deviceId)
        applyEvent(.cancel, for: deviceId)
    }

    func notifyDeviceConnected(_ deviceId: Data) {
        guard statesByDevice[deviceId] != nil && statesByDevice[deviceId] != .idle else { return }
        cancelTimers(for: deviceId)
        applyEvent(.tcpConnected, for: deviceId)
    }

    private func applyEvent(_ event: WakeReconnectEvent, for deviceId: Data) {
        let prev = state(for: deviceId)
        let next = WakeReconnectStateMachine.reduce(state: prev, event: event)
        guard next != prev else { return }
        statesByDevice[deviceId] = next

        switch next {
        case .awaitingApproval(let requestId):
            cancelTimers(for: deviceId)
            let decisionTimeout = Task { [weak self] in
                try? await Task.sleep(
                    nanoseconds: UInt64(WakeProtocolConstants.decisionTimeoutSeconds * 1_000_000_000)
                )
                guard !Task.isCancelled, let self else { return }
                self.applyEvent(.decisionTimedOut(requestId: requestId), for: deviceId)
            }
            timersByDevice[deviceId] = [decisionTimeout]

        case .connecting(let requestId):
            cancelTimers(for: deviceId)
            let connectTimeout = Task { [weak self] in
                try? await Task.sleep(
                    nanoseconds: UInt64(WakeProtocolConstants.connectTimeoutSeconds * 1_000_000_000)
                )
                guard !Task.isCancelled, let self else { return }
                self.applyEvent(.connectTimedOut(requestId: requestId), for: deviceId)
            }
            timersByDevice[deviceId] = [connectTimeout]

        case .idle, .declined, .timedOut, .unreachable,
             .appNotInstalled, .pairingReset, .forgottenByPeer, .busyWithOtherHost:
            cancelTimers(for: deviceId)
            requestToDevice = requestToDevice.filter { $0.value != deviceId }

        case .searching:
            break
        }
    }

    private func cancelTimers(for deviceId: Data) {
        timersByDevice[deviceId]?.forEach { $0.cancel() }
        timersByDevice[deviceId] = nil
    }

    // MARK: - UDP Socket

    private func ensureUdpSocketReady() -> Bool {
        if udpSocketFd >= 0 && replyPort > 0 { return true }

        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }

        var broadcast: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size))
        var reuse: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var bindAddr = sockaddr_in()
        bindAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        bindAddr.sin_family = sa_family_t(AF_INET)
        bindAddr.sin_port = 0
        bindAddr.sin_addr = in_addr(s_addr: INADDR_ANY)

        let bound = withUnsafePointer(to: &bindAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            Darwin.close(fd)
            return false
        }

        var localAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let gotName = withUnsafeMutablePointer(to: &localAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &addrLen)
            }
        }
        guard gotName == 0 else {
            Darwin.close(fd)
            return false
        }

        udpSocketFd = fd
        replyPort = UInt16(bigEndian: localAddr.sin_port)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: socketQueue)
        source.setEventHandler { [weak self] in
            self?.drainIncomingUdp(fd: fd)
        }
        source.resume()
        receiveSource = source
        return true
    }

    private func sendUdpBroadcast(_ payload: Data) {
        let fd = udpSocketFd
        guard fd >= 0 else { return }
        socketQueue.async {
            var dest = sockaddr_in()
            dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            dest.sin_family = sa_family_t(AF_INET)
            dest.sin_port = WakeProtocolConstants.defaultUdpPort.bigEndian
            dest.sin_addr = in_addr(s_addr: INADDR_BROADCAST)

            payload.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                withUnsafePointer(to: &dest) { destPtr in
                    destPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                        _ = Darwin.sendto(
                            fd,
                            base,
                            payload.count,
                            0,
                            sockPtr,
                            socklen_t(MemoryLayout<sockaddr_in>.size)
                        )
                    }
                }
            }
        }
    }

    nonisolated private func drainIncomingUdp(fd: Int32) {
        var buf = [UInt8](repeating: 0, count: 2048)
        let bytesRead = Darwin.recv(fd, &buf, buf.count, MSG_DONTWAIT)
        guard bytesRead > 0 else { return }
        let data = Data(buf[0..<bytesRead])
        guard let reply = WakeReplyPacket.decode(from: data) else { return }
        Task { @MainActor [weak self] in
            self?.handleReply(reply)
        }
    }

    private func handleReply(_ reply: WakeReplyPacket) {
        switch reply {
        case .ack(let requestId, _, let autoApproved):
            guard let deviceId = requestToDevice[requestId] else { return }
            applyEvent(.receivedAck(requestId: requestId, autoApproved: autoApproved), for: deviceId)
        case .nack(let requestId, let reason):
            guard let deviceId = requestToDevice[requestId] else { return }
            applyEvent(.receivedNack(requestId: requestId, reason: reason), for: deviceId)
        case .decision(let requestId, let decision):
            guard let deviceId = requestToDevice[requestId] else { return }
            applyEvent(.receivedDecision(requestId: requestId, decision: decision), for: deviceId)
        }
    }

    // MARK: - USB ADB Fast-Path
}

private extension WakeReconnectCoordinator {
    enum UsbWakeOutcome {
        case sent
        case noUsbDevice
        case appNotInstalled
    }

    nonisolated static func tryUsbAdbWake(
        payloadB64: String,
        hostPort: UInt16
    ) -> UsbWakeOutcome {
        guard let adbPath = findAdbExecutable() else { return .noUsbDevice }
        guard let devicesOut = runProcess(adbPath, args: ["devices"]) else { return .noUsbDevice }
        let serials = devicesOut
            .split(separator: "\n")
            .dropFirst()
            .compactMap { line -> String? in
                let parts = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
                guard parts.count >= 2, parts[1] == "device" else { return nil }
                return String(parts[0])
            }
        guard !serials.isEmpty else { return .noUsbDevice }

        var anySent = false
        var anyMissing = false
        for serial in serials {
            let pkgCheck = runProcess(adbPath, args: ["-s", serial, "shell", "pm", "path", "com.dutoo.dutoo"]) ?? ""
            if pkgCheck.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                anyMissing = true
                continue
            }
            _ = runProcess(adbPath, args: ["-s", serial, "reverse", "tcp:\(hostPort)", "tcp:\(hostPort)"])
            _ = runProcess(
                adbPath,
                args: [
                    "-s", serial, "shell", "am", "broadcast",
                    "-n", "com.dutoo.dutoo/.wake.WakeReceiver",
                    "-a", "com.dutoo.dutoo.ACTION_WAKE_RECONNECT",
                    "--es", "payload", payloadB64,
                    "--ez", "via_usb", "true"
                ]
            )
            anySent = true
        }
        if anySent { return .sent }
        return anyMissing ? .appNotInstalled : .noUsbDevice
    }

    nonisolated static func findAdbExecutable() -> String? {
        let candidates = [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            "\(NSHomeDirectory())/Library/Android/sdk/platform-tools/adb"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    nonisolated static func runProcess(_ path: String, args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
