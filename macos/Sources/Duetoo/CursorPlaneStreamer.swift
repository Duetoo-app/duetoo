import AppKit
import CoreGraphics
import Darwin
import DuetooCore
import Foundation

/// Spec 061 — 120Hz Separate Cursor Plane UDP Unicast streamer (`duetoo-cursor/v1`, port 45890).
///
/// Key improvements:
/// 1. Discovers the peer's exact LAN IP from its "DTCA" ack and switches immediately to
///    direct UDP Unicast (eliminating Wi-Fi router DTIM broadcast throttling & packet drops).
/// 2. Streams the exact live macOS system cursor image + hotspot ("DTCI" PNG packet) whenever
///    the cursor shape/theme changes, preserving user Accessibility colors & custom app cursors.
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
    private var lastCursorHash: Int = 0
    private var peerConfirmed = false
    private var peerAddress: sockaddr_in?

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
        pollTimer.schedule(deadline: .now(), repeating: .microseconds(8_333), leeway: .microseconds(400))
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
        peerAddress = nil
        lastCursorHash = 0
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

        if visible && peerConfirmed {
            sendCursorBitmapIfChanged()
        }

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

    /// Sends the live macOS system cursor PNG + hotspot ("DTCI" header) whenever the cursor changes.
    private func sendCursorBitmapIfChanged() {
        guard let cursor = NSCursor.currentSystem else { return }
        let img = cursor.image
        let hot = cursor.hotSpot
        var hasher = Hasher()
        hasher.combine(Int(img.size.width * 10))
        hasher.combine(Int(img.size.height * 10))
        hasher.combine(Int(hot.x * 10))
        hasher.combine(Int(hot.y * 10))
        if let tiff = img.tiffRepresentation {
            hasher.combine(tiff.count)
            hasher.combine(tiff.prefix(64))
        }
        let hash = hasher.finalize()
        guard hash != lastCursorHash else { return }
        lastCursorHash = hash

        guard let pngData = encodeCursorPng(image: img, targetSize: 48),
              pngData.count <= 1300
        else { return }

        // Wire format "DTCI": [4 magic][1 ver=1][1 hotX_u8][1 hotY_u8][1 sizePx_u8][2 pngLen_be][pngBytes...]
        let scaleX = img.size.width > 0 ? (48.0 / img.size.width) : 1.0
        let scaleY = img.size.height > 0 ? (48.0 / img.size.height) : 1.0
        let hotX = UInt8(min(max((hot.x * scaleX).rounded(), 0), 255))
        let hotY = UInt8(min(max((hot.y * scaleY).rounded(), 0), 255))
        let len = UInt16(pngData.count)

        var packet = Data(capacity: 10 + pngData.count)
        packet.append(contentsOf: [0x44, 0x54, 0x43, 0x49]) // "DTCI"
        packet.append(1)
        packet.append(hotX)
        packet.append(hotY)
        packet.append(48)
        packet.append(UInt8((len >> 8) & 0xFF))
        packet.append(UInt8(len & 0xFF))
        packet.append(pngData)
        sendUdp(packet)
    }

    private func encodeCursorPng(image: NSImage, targetSize: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: targetSize,
            pixelsHigh: targetSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            image.draw(
                in: NSRect(x: 0, y: 0, width: targetSize, height: targetSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private func sendUdp(_ payload: Data) {
        var dest: sockaddr_in
        if let unicast = peerAddress {
            // Direct UDP Unicast to the tablet's LAN IP (0.5ms, zero Wi-Fi DTIM broadcast delay!)
            dest = unicast
        } else {
            dest = sockaddr_in()
            dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            dest.sin_family = sa_family_t(AF_INET)
            dest.sin_port = CursorPlaneConstants.defaultUdpPort.bigEndian
            dest.sin_addr = in_addr(s_addr: INADDR_BROADCAST)
        }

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
        var sender = sockaddr_in()
        var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bytesRead = withUnsafeMutablePointer(to: &sender) { senderPtr in
            senderPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.recvfrom(fd, &buf, buf.count, MSG_DONTWAIT, sockPtr, &senderLen)
            }
        }
        guard bytesRead >= 4,
              buf[0] == 0x44, buf[1] == 0x54, buf[2] == 0x43, buf[3] == 0x41 // "DTCA"
        else { return }

        // Lock onto direct UDP Unicast to this exact tablet IP on port 45890!
        var unicast = sender
        unicast.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        unicast.sin_family = sa_family_t(AF_INET)
        unicast.sin_port = CursorPlaneConstants.defaultUdpPort.bigEndian
        peerAddress = unicast
        lastCursorHash = 0 // Force sending exact macOS cursor image immediately!

        guard !peerConfirmed else { return }
        peerConfirmed = true
        let callback = onPeerCursorPlaneConfirmed
        DispatchQueue.main.async {
            callback?()
        }
    }
}
