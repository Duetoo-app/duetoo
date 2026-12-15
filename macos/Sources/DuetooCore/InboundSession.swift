import Foundation

public struct InboundResult: Equatable {
    public var reply: Data?
    public var negotiated: (HelloMessage, HandshakeReply)?
    public var touches: [TouchEvent]

    public static func == (lhs: InboundResult, rhs: InboundResult) -> Bool {
        lhs.reply == rhs.reply && lhs.touches == rhs.touches
    }
}

/// Bytes arriving on one tablet socket: a HELLO first, then touch packets.
public final class InboundSession {
    private var buffer = Data()
    private var streaming = false

    public init() {}

    /// True after a HELLO was accepted (ACK). Unready sockets never count
    /// toward "last receiver left" teardown.
    public var isReady: Bool { streaming }

    public func receive(_ data: Data) -> InboundResult {
        buffer.append(data)
        var reply: Data?
        var negotiated: (HelloMessage, HandshakeReply)?

        if !streaming {
            while !buffer.isEmpty {
                switch Handshake.decodeHello(buffer) {
                case .needMore:
                    return InboundResult(reply: reply, negotiated: negotiated, touches: [])
                case .rejected:
                    buffer.removeFirst()
                case .ready(let hello, let consumed):
                    buffer.removeFirst(consumed)
                    let decision = Handshake.negotiate(
                        hello,
                        preset: QualityPreset.current(),
                        hostSupportsHevc: HostHevcSupport.isAvailable
                    )
                    reply = Handshake.encodeReply(decision)
                    negotiated = (hello, decision)
                    if case .ack = decision {
                        streaming = true
                    }
                    if streaming || reply != nil {
                        break
                    }
                }
                if streaming || reply != nil {
                    break
                }
            }
        }

        guard streaming else {
            return InboundResult(reply: reply, negotiated: negotiated, touches: [])
        }
        let parsed = TouchPackets.parse(buffer)
        buffer = parsed.leftover
        return InboundResult(reply: reply, negotiated: negotiated, touches: parsed.events)
    }
}
