import XCTest
@testable import DuetooCore
import DuetooCrypto

/// Spec 019 BUG-1 / FR-019-01..05: a socket that closes while its incoming
/// prompt is visible or queued must free the slot for the next device.
final class IncomingDisconnectTests: XCTestCase {
    private var crypto: ScriptedCrypto!
    private var store: InMemoryTrustedDeviceStore!
    private var policy: PairingPolicy!
    private var incoming: IncomingRequestPolicy!
    private var identity: HostIdentity!
    private var vectors: PairingVectors!
    private var now: UInt64 = 1_000_000_000
    private var keepAlive: [NSObject] = []

    override func setUpWithError() throws {
        vectors = try PairingVectorLoader.load()
        crypto = ScriptedCrypto()
        store = InMemoryTrustedDeviceStore()
        policy = PairingPolicy()
        incoming = IncomingRequestPolicy()
        identity = HostIdentity(
            hostId: vectors.ids.hostId.hexData,
            privateKey: vectors.keys.hostPriv.hexData,
            publicKey: vectors.keys.hostPub.hexData,
            hostName: vectors.ids.hostName
        )
    }

    func test_socketClosedWhileWaitingForDecisionFreesPromptSlot() {
        let first = makeAwaitingSession(deviceByte: nil)
        XCTAssertEqual(incoming.visiblePrompt?.sessionToken, first.token)

        first.session.connectionDropped(now: now)

        XCTAssertNil(incoming.visiblePrompt)
        let second = makeAwaitingSession(deviceByte: 0xBB)
        XCTAssertTrue(second.out.showsIncomingPrompt)
        XCTAssertEqual(incoming.visiblePrompt?.sessionToken, second.token)
        XCTAssertEqual(incoming.queuedCount, 0)
    }

    func test_droppedVisibleSessionPromotesQueuedSession() {
        let visible = makeAwaitingSession(deviceByte: nil)
        let queued = makeAwaitingSession(deviceByte: 0xBB)
        XCTAssertFalse(queued.out.showsIncomingPrompt)

        visible.session.connectionDropped(now: now)

        XCTAssertEqual(incoming.visiblePrompt?.sessionToken, queued.token)
        XCTAssertEqual(incoming.queuedCount, 0)
    }

    func test_droppedQueuedSessionLeavesVisiblePromptAlone() {
        let visible = makeAwaitingSession(deviceByte: nil)
        let queued = makeAwaitingSession(deviceByte: 0xBB)

        queued.session.connectionDropped(now: now)

        XCTAssertEqual(incoming.visiblePrompt?.sessionToken, visible.token)
        XCTAssertEqual(incoming.queuedCount, 0)
    }

    func test_dropDoesNotRecordDeclineCooldownForSameDevice() {
        let first = makeAwaitingSession(deviceByte: nil)
        first.session.connectionDropped(now: now)

        let retry = makeAwaitingSession(deviceByte: nil)

        XCTAssertTrue(retry.out.showsIncomingPrompt)
        XCTAssertEqual(retry.session.state, .awaitingHostDecision)
    }

    func test_dropOfSessionThatNeverReachedPromptIsHarmless() {
        let visible = makeAwaitingSession(deviceByte: nil)
        let idle = makeSession()
        _ = idle.session.receive(helloV2(), now: now)

        idle.session.connectionDropped(now: now)

        XCTAssertEqual(incoming.visiblePrompt?.sessionToken, visible.token)
    }

    func test_pruneAfterDropOfBothLeavesNoStaleVisibleEntry() {
        let first = makeAwaitingSession(deviceByte: nil)
        let second = makeAwaitingSession(deviceByte: 0xBB)

        first.session.connectionDropped(now: now)
        incoming.pruneDead(liveTokens: [], now: now)

        XCTAssertNil(incoming.visiblePrompt)
        XCTAssertEqual(second.session.state, .awaitingHostDecision)
    }

    // MARK: - Helpers

    private struct Made {
        let session: HostSession
        let token: ObjectIdentifier
        var out = HostSessionOutput()
    }

    private func makeSession() -> Made {
        let keep = NSObject()
        keepAlive.append(keep)
        let token = ObjectIdentifier(keep)
        let session = HostSession(
            remoteAddress: "10.0.0.5",
            transport: .wifi,
            sessionToken: token,
            identity: identity,
            crypto: crypto,
            aead: crypto,
            store: store,
            policy: policy,
            incoming: incoming,
            now: now
        )
        return Made(session: session, token: token)
    }

    private func makeAwaitingSession(deviceByte: UInt8?) -> Made {
        var made = makeSession()
        made.out = made.session.receive(helloV2(), now: now)
        var ident = vectors.payloads.IDENT.hexData
        if let deviceByte { ident[0] = deviceByte }
        let frame = AuthFrames.encode(
            AuthFrames.Frame(type: .ident, payload: ident)
        )
        made.out.merge(made.session.receive(frame, now: now))
        XCTAssertEqual(made.session.state, .awaitingHostDecision)
        return made
    }

    private func helloV2() -> Data {
        Handshake.encodeHello(HelloMessage(
            version: 3,
            widthPx: 2560,
            heightPx: 1600,
            densityDpi: 280,
            profiles: [AvcProfile(profile: 100, level: 40)]
        ))
    }
}

private extension HostSessionOutput {
    var showsIncomingPrompt: Bool {
        events.contains {
            if case .needsIncomingPrompt = $0 { return true }
            return false
        }
    }
}
