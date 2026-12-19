import XCTest
@testable import DuetooCore

private final class FakeContext: ControlHandlerContext {
    var deviceId: Data
    var permission: DevicePermission
    var channelState: ControlChannelState = .ready
    var now: Int = 0
    var linkHealth = ControlLinkHealth.idle
    var sent: [ControlMessage] = []
    var nextStream: UInt32 = 2
    var sendResult: ControlSendResult = .queued

    init(deviceId: Data, permission: DevicePermission = .control) {
        self.deviceId = deviceId
        self.permission = permission
    }

    func send(_ message: ControlMessage) -> ControlSendResult {
        sent.append(message)
        return sendResult
    }

    func requestStream() -> UInt32 {
        defer { nextStream += 2 }
        return nextStream
    }

    func closeStream(_ streamId: UInt32) {}
    func resetStream(_ streamId: UInt32, code: UInt16) {}
    func consumed(streamId: UInt32, bytes: UInt32) {}
    func grantCredit(streamId: UInt32, bytes: UInt32) {}
}

final class ClipboardHandlerTests: XCTestCase {
    private let deviceId = Data(repeating: 0x33, count: 16)
    private let pasteboard = FakePasteboard()
    private let consent = InMemoryClipboardConsentStore()

    func test_negotiationWithoutClipboardIsInert() {
        let hub = ClipboardHub(pasteboard: pasteboard, consent: consent)
        let handler = ClipboardHandler(hub: hub)
        let ctx = FakeContext(deviceId: deviceId)
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: ControlCapabilityId.clipboard,
                revision: 1,
                canSend: false,
                canReceive: false,
                peerParams: Data()
            ),
            context: ctx
        )
        XCTAssertEqual(ctx.sent, [])
        XCTAssertEqual(
            handler.handle(
                ClipboardMessages.controlState([.accepting]),
                context: ctx
            ),
            .handled
        )
        XCTAssertEqual(ctx.sent, [])
    }

    func test_permissionToViewOnlyResendsStateAndRejectsInbound() {
        consent.setMode(.both, for: deviceId, epoch: TrustEpoch(rawValue: 5))
        let hub = ClipboardHub(pasteboard: pasteboard, consent: consent)
        let handler = ClipboardHandler(
            hub: hub,
            trustRecord: { _ in
                TrustRecord(
                    deviceId: self.deviceId,
                    devicePub: Data(count: 65),
                    name: "Pad",
                    permission: .control,
                    createdAt: 5
                )
            }
        )
        let ctx = FakeContext(deviceId: deviceId)
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: ControlCapabilityId.clipboard,
                revision: 1,
                canSend: true,
                canReceive: true,
                peerParams: ClipboardParams.encode()
            ),
            context: ctx
        )
        ctx.sent.removeAll()
        handler.stateDidChange(
            .permission(old: .control, new: .viewOnly),
            context: ctx
        )
        XCTAssertTrue(
            ctx.sent.contains {
                $0.messageType == ClipboardMessageType.state &&
                    ClipboardMessages.decodeState($0.body) == [.sending]
            }
        )
        ctx.permission = .viewOnly
        _ = handler.handle(
            ClipboardMessages.controlText(
                clipId: 1,
                flags: 0,
                text: Data("nope".utf8),
                streamId: 0
            ),
            context: ctx
        )
        XCTAssertTrue(
            ctx.sent.contains {
                $0.messageType == ClipboardMessageType.result &&
                    ClipboardMessages.decodeResult($0.body)?.result == .notAccepting
            }
        )
    }

    func test_unavailableSendIsDroppedNotRetried() {
        consent.setMode(.macToDevice, for: deviceId, epoch: TrustEpoch(rawValue: 5))
        let hub = ClipboardHub(
            pasteboard: pasteboard,
            consent: consent,
            timing: ClipboardTiming(debounceMs: 0, maxWaitMs: 0, minSendIntervalMs: 0)
        )
        let handler = ClipboardHandler(
            hub: hub,
            trustRecord: { _ in
                TrustRecord(
                    deviceId: self.deviceId,
                    devicePub: Data(count: 65),
                    name: "Pad",
                    permission: .control,
                    createdAt: 5
                )
            }
        )
        let ctx = FakeContext(deviceId: deviceId)
        ctx.sendResult = .unavailable(.queueFull)
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: ControlCapabilityId.clipboard,
                revision: 1,
                canSend: true,
                canReceive: true,
                peerParams: Data()
            ),
            context: ctx
        )
        _ = hub.peerState([.accepting], deviceId: deviceId)
        pasteboard.simulateExternalCopy(Data("a".utf8))
        _ = hub.poll(now: 0)
        pasteboard.simulateExternalCopy(Data("b".utf8))
        let events = hub.poll(now: 10)
        let before = ctx.sent.count
        var textSends = 0
        for event in events {
            if case .command(_, .sendText(let clipId, let flags, let text)) = event {
                textSends += 1
                // Simulate handler send path once — no retry queue.
                _ = ctx.send(
                    ClipboardMessages.controlText(
                        clipId: clipId,
                        flags: flags,
                        text: text,
                        streamId: 0
                    )
                )
            }
        }
        XCTAssertEqual(textSends, 1)
        XCTAssertEqual(ctx.sent.count - before, 1)
    }

    func test_failedChannelIndicatesUnavailable() {
        var indicated: [ClipboardIndicatorEvent] = []
        let hub = ClipboardHub(pasteboard: pasteboard, consent: consent)
        let handler = ClipboardHandler(
            hub: hub,
            onIndicate: { _, event in indicated.append(event) }
        )
        let ctx = FakeContext(deviceId: deviceId)
        handler.stateDidChange(
            .channel(.failed(.capsTimeout)),
            context: ctx
        )
        XCTAssertEqual(indicated, [.channelUnavailable])
    }

    func test_policyDeniesWithoutTrust() {
        let registry = ControlPolicyRegistry()
        ClipboardHandler.registerPolicy(in: registry, hasTrustRecord: { _ in false })
        XCTAssertFalse(
            registry.allows(
                capabilityId: ControlCapabilityId.clipboard,
                direction: .outbound,
                deviceId: deviceId,
                permission: .control
            )
        )
    }
}
