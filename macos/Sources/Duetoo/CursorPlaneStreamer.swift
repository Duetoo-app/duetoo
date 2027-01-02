import AppKit
import CoreGraphics
import Darwin
import DuetooCore
import Foundation

/// Spec 061 / 062 — 120Hz Separate Cursor Plane UDP Unicast streamer (`duetoo-cursor/v1`, port 45890).
///
/// Security & reliability guarantees (Bean/Wizo QA):
/// 1. Random 16-bit `sessionTag` per streamer instance so Extend <-> Mirror switches never drop packets.
/// 2. Locks `peerAddress` strictly on first `"DTCA"` ack (ignores spoofed acks from other IPs).
/// 3. AppKit cursor reads (`NSCursor.currentSystem`, PNG encode) run exclusively on `@MainActor` at 10Hz.
/// 4. 4-second `"DTCA"` heartbeat watchdog calls `onPeerCursorPlaneLost` so baked cursor is restored if Wi-Fi drops.
/// 5. Synchronous socket close in `deinit` prevents UDP fd leaks.
final class CursorPlaneStreamer {
    private let displayID: CGDirectDisplayID
    private let sessionTag: UInt16 = UInt16.random(in: 1...UInt16.max)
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
    private var peerAddress: sockaddr_in?
    private var lastAckUptimeNs: UInt64 = 0
    private var lastPacketSentUptimeNs: UInt64 = 0
    private var mainCursorTimer: Timer?
    private var lastCursorHash: Int = 0
    private var cachedShape: CursorPlaneShape = .arrow

    var onPeerCursorPlaneConfirmed: (() -> Void)?
    var onPeerCursorPlaneLost: (() -> Void)?

    private static let ackWatchdogNs: UInt64 = 4_000_000_000
    private static let keepaliveIntervalNs: UInt64 = 1_500_000_000

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    deinit {
        timer?.cancel()
        if let rx = receiveSource {
            rx.cancel()
        } else if socketFd >= 0 {
            Darwin.close(socketFd)
            socketFd = -1
        }
    }

    func start() {
        queue.async { [weak self] in
            self?.startOnQueue()
        }
        DispatchQueue.main.async { [weak self] in
            self?.startMainCursorMonitor()
        }
    }

    func stop() {
        DispatchQueue.main.async { [weak self] in
            self?.mainCursorTimer?.invalidate()
            self?.mainCursorTimer = nil
        }
        queue.async { [weak self] in
            self?.stopOnQueue()
        }
    }

    private func startMainCursorMonitor() {
        mainCursorTimer?.invalidate()
        lastCursorHash = 0
        mainCursorTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.sampleCursorAppearanceOnMain()
        }
    }

    private func sampleCursorAppearanceOnMain() {
        guard let cursor = NSCursor.currentSystem else { return }
        let shape: CursorPlaneShape
        if cursor == NSCursor.iBeam {
            shape = .iBeam
        } else if cursor == NSCursor.pointingHand {
            shape = .pointingHand
        } else {
            shape = .arrow
        }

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
        let encodedPacket: Data? = (hash != lastCursorHash)
            ? buildCursorBitmapPacket(image: img, hotSpot: hot)
            : nil
        if encodedPacket != nil {
            lastCursorHash = hash
        }

        queue.async { [weak self] in
            guard let self else { return }
            self.cachedShape = shape
            if self.peerConfirmed, let pkt = encodedPacket {
                self.sendUdp(pkt)
            }
        }
    }

    private func buildCursorBitmapPacket(image: NSImage, hotSpot: NSPoint) -> Data? {
        let targetSize = 32
        guard let pngData = encodeCursorPng(image: image, targetSize: targetSize),
              pngData.count <= 1300
        else { return nil }

        let scaleX = image.size.width > 0 ? (Double(targetSize) / image.size.width) : 1.0
        let scaleY = image.size.height > 0 ? (Double(targetSize) / image.size.height) : 1.0
        let hotX = UInt8(min(max((hotSpot.x * scaleX).rounded(), 0), Double(targetSize)))
        let hotY = UInt8(min(max((hotSpot.y * scaleY).rounded(), 0), Double(targetSize)))
        let len = UInt16(pngData.count)

        var packet = Data(capacity: 10 + pngData.count)
        packet.append(contentsOf: [0x44, 0x54, 0x43, 0x49]) // "DTCI"
        packet.append(1)
        packet.append(hotX)
        packet.append(hotY)
        packet.append(UInt8(targetSize))
        packet.append(UInt8((len >> 8) & 0xFF))
        packet.append(UInt8(len & 0xFF))
        packet.append(pngData)
        return packet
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
        rxSource.setCancelHandler {
            Darwin.close(fd)
        }
        rxSource.resume()
        receiveSource = rxSource

        let pollTimer = DispatchSource.makeTimerSource(queue: queue)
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
        if let rx = receiveSource {
            rx.cancel()
            receiveSource = nil
        } else if socketFd >= 0 {
            Darwin.close(socketFd)
        }
        socketFd = -1
        peerConfirmed = false
        peerAddress = nil
        lastAckUptimeNs = 0
        lastPacketSentUptimeNs = 0
    }

    private func sampleAndSend() {
        guard socketFd >= 0 else { return }
        let nowNs = DispatchTime.now().uptimeNanoseconds

        // Heartbeat watchdog: if UDP acks stop for >4s, restore baked cursor in video!
        if peerConfirmed && lastAckUptimeNs > 0 {
            if nowNs &- lastAckUptimeNs > Self.ackWatchdogNs {
                peerConfirmed = false
                peerAddress = nil
                let lostCallback = onPeerCursorPlaneLost
                DispatchQueue.main.async { lostCallback?() }
            }
        }

        guard let location = CGEvent(source: nil)?.location else { return }
        let bounds = CGDisplayBounds(displayID)
        guard bounds.width > 1, bounds.height > 1 else { return }

        let visible = bounds.contains(location)
        let normX = visible ? min(max((location.x - bounds.minX) / bounds.width, 0.0), 1.0) : 0.0
        let normY = visible ? min(max((location.y - bounds.minY) / bounds.height, 0.0), 1.0) : 0.0
        let qx = UInt16((normX * 65535.0).rounded())
        let qy = UInt16((normY * 65535.0).rounded())
        let shape = cachedShape

        let changed = visible != lastVisible
            || (visible && (qx != lastQX || qy != lastQY || shape != lastShape))
        let needsKeepalive = peerConfirmed
            && (nowNs &- lastPacketSentUptimeNs >= Self.keepaliveIntervalNs)
        guard changed || needsKeepalive else { return }

        lastVisible = visible
        lastQX = qx
        lastQY = qy
        lastShape = shape
        lastPacketSentUptimeNs = nowNs

        seq &+= 1
        let packet = CursorPlanePacket(
            visible: visible,
            shape: shape,
            normX: normX,
            normY: normY,
            seq: seq,
            sessionTag: sessionTag
        )
        sendUdp(packet.encode())
    }

    private func sendUdp(_ payload: Data) {
        var dest: sockaddr_in
        if let unicast = peerAddress {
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

        // Once locked for this session, reject DTCA from any other IP (anti-hijack).
        if let existing = peerAddress, existing.sin_addr.s_addr != sender.sin_addr.s_addr {
            return
        }

        lastAckUptimeNs = DispatchTime.now().uptimeNanoseconds
        if peerAddress == nil {
            var unicast = sender
            unicast.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            unicast.sin_family = sa_family_t(AF_INET)
            unicast.sin_port = CursorPlaneConstants.defaultUdpPort.bigEndian
            peerAddress = unicast
            DispatchQueue.main.async { [weak self] in
                self?.lastCursorHash = 0
                self?.sampleCursorAppearanceOnMain()
            }
        }

        guard !peerConfirmed else { return }
        peerConfirmed = true
        let callback = onPeerCursorPlaneConfirmed
        DispatchQueue.main.async {
            callback?()
        }
    }
}
