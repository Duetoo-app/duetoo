import XCTest
@testable import DuetooCore

final class ClipboardCoverageTests: XCTestCase {
    private let devA = Data(repeating: 0x11, count: 16)
    private let devB = Data(repeating: 0x22, count: 16)

    func test_clipboardIndicatorCopy_allCases() {
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .synced(direction: .macToDevice, byteCount: 42)),
            "Last: Mac → device, 42 B"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .synced(direction: .deviceToMac, byteCount: 2048)),
            "Last: Device → Mac, 2.0 KB"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .skipped(.sensitive)),
            "Last: skipped (sensitive)"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .skipped(.tooLarge)),
            "Last: too large"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .skipped(.empty)),
            "Last: skipped"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .result(.writeFailed)),
            "Last: device could not apply"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .result(.unavailable)),
            "Blocked by macOS"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .blockedByMacOS),
            "Blocked by macOS"
        )
        XCTAssertTrue(
            ClipboardIndicatorCopy.line(for: .result(.applied)).hasPrefix("Last: ")
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .channelUnavailable),
            "Clipboard: channel unavailable"
        )
        XCTAssertEqual(
            ClipboardIndicatorCopy.line(for: .paused),
            "Clipboard: paused"
        )
        for mode in [ClipboardMode.off, .macToDevice, .deviceToMac, .both] {
            XCTAssertTrue(ClipboardIndicatorCopy.line(for: .mode(mode)).hasPrefix("Clipboard: "))
        }
    }

    func test_fakePasteboard_writeBlockedAndConcealed() {
        let pb = FakePasteboard()
        pb.blocked = true
        XCTAssertEqual(pb.write(text: Data("x".utf8), clipId: 1, concealed: false), .failed)
        XCTAssertNil(pb.readString())

        pb.blocked = false
        let res = pb.write(text: Data("secret".utf8), clipId: 7, concealed: true)
        XCTAssertFalse(res.failed)
        XCTAssertEqual(res.newChangeCount, 1)
        XCTAssertTrue(pb.types.contains(ClipboardPasteboardType.concealed))
        XCTAssertNotNil(pb.readDuetooMarker())
    }

    func test_clipboardHub_shouldPollSetModeBlockedPrecheckTickApplyWriteAndRelay() {
        let pb = FakePasteboard()
        let consent = InMemoryClipboardConsentStore()
        let hub = ClipboardHub(pasteboard: pb, consent: consent, timing: ClipboardTiming(debounceMs: 0, minSendIntervalMs: 0))
        let recA = TrustRecord(deviceId: devA, devicePub: Data(repeating: 1, count: 65), name: "A", permission: .control, createdAt: 1)
        let recB = TrustRecord(deviceId: devB, devicePub: Data(repeating: 2, count: 65), name: "B", permission: .control, createdAt: 1)

        consent.setMode(.both, for: devA, epoch: recA.epoch)
        consent.setMode(.both, for: devB, epoch: recB.epoch)
        _ = hub.attach(deviceId: devA, record: recA, permission: .control, peerMaxTextBytes: 4096)
        _ = hub.attach(deviceId: devB, record: recB, permission: .control, peerMaxTextBytes: 4096)

        XCTAssertFalse(hub.shouldPoll)
        _ = hub.peerState([.accepting, .sending], deviceId: devA)
        XCTAssertTrue(hub.shouldPoll)

        let modeEvents = hub.setMode(.macToDevice, deviceId: devA, epoch: recA.epoch)
        XCTAssertFalse(modeEvents.isEmpty)

        pb.changeCount += 1
        pb.blocked = true
        let blockedEvents = hub.poll(now: 100)
        XCTAssertFalse(blockedEvents.isEmpty)
        pb.blocked = false

        pb.simulateExternalCopy(Data("pw".utf8), types: [ClipboardPasteboardType.utf8PlainText, ClipboardPasteboardType.concealed])
        let skippedEvents = hub.poll(now: 200)
        XCTAssertTrue(skippedEvents.contains {
            if case .indicate(_, .skipped(.sensitive)) = $0 { return true }
            return false
        })

        _ = hub.tick(now: 300)

        let applyEvents = hub.applyWrite(deviceId: devA, text: Data("hello".utf8), clipId: 99, concealed: false)
        XCTAssertNotNil(applyEvents)

        _ = hub.setMode(.both, deviceId: devA, epoch: recA.epoch)
        let remoteEvents = hub.remoteText(deviceId: devA, clipId: 101, flags: 0, text: Data("fromA".utf8), streamId: 0, now: 400)
        XCTAssertFalse(remoteEvents.isEmpty)
    }

    func test_clipboardHandler_fullLifecycleMessagesAndRelayFilter() {
        let pb = FakePasteboard()
        let consent = InMemoryClipboardConsentStore()
        let hub = ClipboardHub(pasteboard: pb, consent: consent)
        let recA = TrustRecord(deviceId: devA, devicePub: Data(repeating: 1, count: 65), name: "A", permission: .control, createdAt: 1)
        let recB = TrustRecord(deviceId: devB, devicePub: Data(repeating: 2, count: 65), name: "B", permission: .control, createdAt: 1)
        consent.setMode(.both, for: devA, epoch: recA.epoch)
        consent.setMode(.both, for: devB, epoch: recB.epoch)

        let defaultHandler = ClipboardHandler(hub: hub)
        XCTAssertEqual(defaultHandler.descriptor.id, ControlCapabilityId.clipboard)

        var indicators: [(Data, ClipboardIndicatorEvent)] = []
        let handler = ClipboardHandler(
            hub: hub,
            trustRecord: { id in id == self.devA ? recA : recB },
            onIndicate: { id, ev in indicators.append((id, ev)) }
        )

        let ctxA = TestControlContext(deviceId: devA, permission: .control, now: { 1_000 })
        let ctxB = TestControlContext(deviceId: devB, permission: .control, now: { 1_000 })
        let cap = NegotiatedCapability(id: ControlCapabilityId.clipboard, revision: 1, canSend: true, canReceive: true, peerParams: Data())

        handler.sessionDidNegotiate(cap, context: ctxA)
        handler.sessionDidNegotiate(cap, context: ctxB)

        _ = handler.handle(ClipboardMessages.controlState([.accepting, .sending]), context: ctxA)
        _ = handler.handle(ClipboardMessages.controlState([.accepting, .sending]), context: ctxB)
        _ = handler.handle(ControlMessage(capabilityId: ControlCapabilityId.clipboard, messageType: ClipboardMessageType.state, body: Data()), context: ctxA)

        let textMsg = ClipboardMessages.controlText(clipId: 55, flags: 0, text: Data("hello from phone".utf8), streamId: 7)
        XCTAssertEqual(handler.handle(textMsg, context: ctxA), .handled)
        XCTAssertFalse(ctxA.consumedBytes.isEmpty)
        XCTAssertEqual(pb.writes.count, 1)

        XCTAssertEqual(
            handler.handle(ControlMessage(capabilityId: ControlCapabilityId.clipboard, messageType: ClipboardMessageType.text, body: Data()), context: ctxA),
            .handled
        )

        let resMsg = ClipboardMessages.controlResult(clipId: 55, result: .applied, streamId: 0)
        XCTAssertEqual(handler.handle(resMsg, context: ctxA), .handled)
        XCTAssertTrue(indicators.contains { $0.1 == .result(.applied) })
        XCTAssertEqual(
            handler.handle(ControlMessage(capabilityId: ControlCapabilityId.clipboard, messageType: ClipboardMessageType.result, body: Data()), context: ctxA),
            .handled
        )

        XCTAssertEqual(
            handler.handle(ControlMessage(capabilityId: ControlCapabilityId.clipboard, messageType: 0xEE, body: Data()), context: ctxA),
            .unsupportedType
        )

        handler.streamDidReset(streamId: 7, code: 0, origin: .remote)
        handler.stateDidChange(.channel(.ready), context: ctxA)
        handler.stateDidChange(.channel(.failed(.violations)), context: ctxA)
        handler.stateDidChange(.policy(allowed: true), context: ctxA)
        handler.stateDidChange(.permission(old: .control, new: .viewOnly), context: ctxA)
        XCTAssertTrue(indicators.contains { $0.1 == .channelUnavailable })

        handler.detachDevice(devB)
        handler.sessionDidClose(.peerEnded)
    }
}
