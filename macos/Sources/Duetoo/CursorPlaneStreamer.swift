import AppKit
import CoreGraphics
import Darwin
import DuetooCore
import Foundation

/// Spec 061 — 120Hz Separate Cursor Plane UDP streamer (`duetoo-cursor/v1`, port 45890).
/// Decouples cursor motion from video encode/decode latency just like Apple Sidecar.
/// Automatically confirms peer support via a 4-byte "DTCA" UDP ack before hiding
/// the baked-in video cursor so USB-only/isolated networks never lose the cursor.
final class CursorPlaneStreamer {
    private let displayID: CGDirectDisplayID
    private let queue = DispatchQueue(label: "com.duetoo.cursor-plane", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var receiveSource: DispatchSourceRead?
    private var socketFd: Int32 = -1
    private var seq: UInt32 = 0
    private var lastVisible = false
    private var lastQX: UInt16 = 0
    private var lastQY: UInt16 = 0
    private var lastShape: CursorPlaneShape = .arrow
    private var peerConfirmed = false

    var onPeerCursorPlaneConfirmed: (() -> Void)?

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    deinit {
        stop()
    }

    func start() {
        queue.async { [weak self] in
            self?.startOnQueue()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopOnQueue()
        }
    }

    private func startOnQueue() {
        guard timer == nil else { return }
        let fd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }

        var broadcast: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &broadcast, socklen_t(MemoryLayout<Int32>.size))
        socketFd = fd

        let rxSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        rxSource.setEventHandler { [weak self] in
            self?.drainAck(fd: fd)
        }
        rxSource.resume()
        receiveSource = rxSource

        let pollTimer = DispatchSource.makeTimerSource(queue: queue)
        // 120Hz (~8.3ms) cursor polling — zero idle packets when cursor is stationary.
        pollTimer.schedule(deadline: .now(), repeating: .microseconds(8_333), leeway: .microseconds(500))
        pollTimer.setEventHandler { [weak self] in
            self?.sampleAndSend()
        }
        pollTimer.resume()
        timer = pollTimer
    }

    private func stopOnQueue() {
        timer?.cancel()
        timer = nil
        receiveSource?.cancel()
        receiveSource = nil
        if socketFd >= 0 {
            Darwin.close(socketFd)
            socketFd = -1
        }
        peerConfirmed = false
    }

    private func sampleAndSend() {
        guard socketFd >= 0,
              let location = CGEvent(source: nil)?.location
        else { return }

        let bounds = CGDisplayBounds(displayID)
        guard bounds.width > 1, bounds.height > 1 else { return }

        let visible = bounds.contains(location)
        let normX = visible ? min(max((location.x - bounds.minX) / bounds.width, 0.0), 1.0) : 0.0
        let normY = visible ? min(max((location.y - bounds.minY) / bounds.height, 0.0), 1.0) : 0.0
        let qx = UInt16((normX * 65535.0).rounded())
        let qy = UInt16((normY * 65535.0).rounded())
        let shape = detectCursorShape()

        // Skip sending duplicate stationary packets unless visibility or position changed.
        if visible == lastVisible && (!visible || (qx == lastQX && qy == lastQY && shape == lastShape)) {
            return
        }
        lastVisible = visible
        lastQX = qx
        lastQY = qy
        lastShape = shape

        seq &+= 1
        let packet = CursorPlanePacket(
            visible: visible,
            shape: shape,
            normX: normX,
            normY: normY,
            seq: seq
        )
        sendUdp(packet.encode())
    }

    private func detectCursorShape() -> CursorPlaneShape {
        guard let current = NSCursor.currentSystem else { return .arrow }
        if current == NSCursor.iBeam { return .iBeam }
        if current == NSCursor.pointingHand { return .pointingHand }
        return .arrow
    }

    private func sendUdp(_ payload: Data) {
        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = CursorPlaneConstants.defaultUdpPort.bigEndian
        dest.sin_addr = in_addr(s_addr: INADDR_BROADCAST)

        payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            withUnsafePointer(to: &dest) { destPtr in
                destPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    _ = Darwin.sendto(
                        socketFd,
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

    private func drainAck(fd: Int32) {
        var buf = [UInt8](repeating: 0, count: 16)
        let bytesRead = Darwin.recv(fd, &buf, buf.count, MSG_DONTWAIT)
        guard bytesRead >= 4,
              buf[0] == 0x44, buf[1] == 0x54, buf[2] == 0x43, buf[3] == 0x41 // "DTCA"
        else { return }
        guard !peerConfirmed else { return }
        peerConfirmed = true
        let callback = onPeerCursorPlaneConfirmed
        DispatchQueue.main.async {
            callback?()
        }
    }
}
