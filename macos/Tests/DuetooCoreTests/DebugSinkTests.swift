import XCTest
@testable import DuetooCore

#if DEBUG
private final class AllowAll: ControlFeaturePolicy {
    func allows(direction: ControlPolicyDirection, deviceId: Data, permission: DevicePermission) -> Bool { true }
}

/// Spec 029 slice 5: the debug-only `0xFF01` sink (Decision 10, H-029-05).
final class DebugSinkTests: XCTestCase {
    private var clock = 0
    private let sink = DebugSinkHandler()

    private func readyDispatcher() -> ControlDispatcher {
        let registry = ControlPolicyRegistry()
        DebugSinkHandler.registerPolicy(in: registry)
        let dispatcher = ControlDispatcher(
            side: .host, deviceId: Data(repeating: 1, count: 16), permission: .control,
            registry: registry, handlers: [sink], clock: { [unowned self] in self.clock }
        )
        dispatcher.start()
        _ = dispatcher.drainOutbound()
        let caps = CapsMessage(entries: [.core(), DebugSinkHandler.descriptor.entry])
        dispatcher.receive(ControlMessage(
            flags: [.mustUnderstand], capabilityId: 1, messageType: 1, body: caps.encode() ?? Data()
        ).encode())
        _ = dispatcher.drainOutbound()
        return dispatcher
    }

    func test_descriptorIsTheDebugIdWithBulkPriority() {
        XCTAssertEqual(DebugSinkHandler.descriptor.id, 0xFF01)
        XCTAssertEqual(DebugSinkHandler.descriptor.priority, .bulk)
        XCTAssertEqual(sink.descriptor, DebugSinkHandler.descriptor)
    }

    func test_echoRepliesWithTheSameBody() {
        let dispatcher = readyDispatcher()
        dispatcher.receive(ControlMessage(capabilityId: 0xFF01, messageType: DebugSinkMessage.echo, body: Data([1, 2, 3])).encode())
        let out = dispatcher.drainOutbound()
        XCTAssertEqual(out.count, 1)
        XCTAssertEqual(out[0].messageType, DebugSinkMessage.echoReply)
        XCTAssertEqual(out[0].body, Data([1, 2, 3]))
    }

    func test_pushedBytesAreCountedAndCreditIsReturned() {
        let dispatcher = readyDispatcher()
        for _ in 0..<2 {
            dispatcher.receive(ControlMessage(
                flags: [.flowControlled], capabilityId: 0xFF01,
                messageType: DebugSinkMessage.push, streamId: 1, body: Data(count: 20_000)
            ).encode())
        }
        let credits = dispatcher.drainOutbound().filter { $0.messageType == CoreMessageType.credit }
        XCTAssertFalse(credits.isEmpty)
        XCTAssertEqual(sink.receivedBytes, 40_000)
        dispatcher.receive(ControlMessage(capabilityId: 0xFF01, messageType: DebugSinkMessage.stats).encode())
        let stats = dispatcher.drainOutbound().first { $0.messageType == DebugSinkMessage.statsReply }
        XCTAssertEqual(stats?.body, Data([0, 0, 0, 0, 0, 0, 0x9C, 0x40]))
    }

    func test_unknownMessageTypesAreReportedUnsupported() {
        let dispatcher = readyDispatcher()
        let outcome = sink.handle(
            ControlMessage(capabilityId: 0xFF01, messageType: 0x77),
            context: dispatcher
        )
        XCTAssertEqual(outcome, .unsupportedType)
    }

    func test_closeAndResetNeverCrash() {
        sink.sessionDidClose(.connectionLost)
        sink.streamDidReset(streamId: 1, code: 1, origin: .remote)
        sink.stateDidChange(.policy(allowed: true), context: readyDispatcher())
        sink.sessionDidNegotiate(
            NegotiatedCapability(id: 0xFF01, revision: 1, canSend: true, canReceive: true, peerParams: Data()),
            context: readyDispatcher()
        )
    }
}
#endif
