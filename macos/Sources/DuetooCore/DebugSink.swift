#if DEBUG
import Foundation

/// Message types of the debug sink capability (`0xFF01`, Decision 10).
public enum DebugSinkMessage {
    public static let push: UInt16 = 1
    public static let echo: UInt16 = 2
    public static let echoReply: UInt16 = 3
    public static let stats: UInt16 = 4
    public static let statsReply: UInt16 = 5
}

private final class DebugSinkPolicy: ControlFeaturePolicy {
    func allows(direction: ControlPolicyDirection, deviceId: Data, permission: DevicePermission) -> Bool { true }
}

/// Debug-only capability for tests and hardware checks: counts pushed bytes with flow
/// control, echoes small bodies and reports totals. Compiled out of release builds.
public final class DebugSinkHandler: ControlCapabilityHandler {
    public static let capabilityId: UInt16 = 0xFF01
    public static let descriptor = CapabilityDescriptor(
        id: capabilityId, maxRevision: 1, roles: [.send, .receive], params: Data(), priority: .bulk
    )

    public static func registerPolicy(in registry: ControlPolicyRegistry) {
        registry.register(capabilityId: capabilityId, policy: DebugSinkPolicy())
    }

    public private(set) var receivedBytes: UInt64 = 0
    public var descriptor: CapabilityDescriptor { Self.descriptor }

    public init() {}

    public func sessionDidNegotiate(_ capability: NegotiatedCapability, context: ControlHandlerContext) {}

    public func handle(_ message: ControlMessage, context: ControlHandlerContext) -> ControlHandleOutcome {
        switch message.messageType {
        case DebugSinkMessage.push:
            receivedBytes += UInt64(message.body.count)
            context.consumed(streamId: message.streamId, bytes: UInt32(message.body.count))
        case DebugSinkMessage.echo:
            _ = context.send(reply(DebugSinkMessage.echoReply, message.body))
        case DebugSinkMessage.stats:
            var total = Data()
            total.appendBigEndian(receivedBytes)
            _ = context.send(reply(DebugSinkMessage.statsReply, total))
        default:
            return .unsupportedType
        }
        return .handled
    }

    public func streamDidReset(streamId: UInt32, code: UInt16, origin: ControlStreamOrigin) {}
    public func stateDidChange(_ change: ControlStateChange, context: ControlHandlerContext) {}
    public func sessionDidClose(_ reason: ControlCloseReason) {}

    private func reply(_ type: UInt16, _ body: Data) -> ControlMessage {
        ControlMessage(capabilityId: Self.capabilityId, messageType: type, body: body)
    }
}
#endif
