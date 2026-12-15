import XCTest
@testable import DuetooCore
import DuetooCrypto

/// Interim review B1 (incoming queue UI) + B3 (QR verify-then-consume).
final class InterimReviewB1B3Tests: XCTestCase {
    private var crypto: ScriptedCrypto!
    private var store: InMemoryTrustedDeviceStore!
    private var policy: PairingPolicy!
    private var incoming: IncomingRequestPolicy!
    private var identity: HostIdentity!
    private var vectors: PairingVectors!
    private var transport: TransportVectors!
    private var now: UInt64 = 1_000_000_000

    override func setUpWithError() throws {
        vectors = try PairingVectorLoader.load()
        transport = try TransportVectorLoader.load()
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

    // MARK: - B1

    func test_enqueuedDeviceDoesNotEmitNeedsIncomingPrompt() {
        let keepA = NSObject()
        let keepB = NSObject()
        let sessionA = makeSession(token: ObjectIdentifier(keepA))
        var outA = sessionA.receive(helloV2(), now: now)
        outA.merge(sessionA.receive(vectors.frames.IDENT.hexData, now: now))
        XCTAssertEqual(sessionA.state, .awaitingHostDecision)
        XCTAssertTrue(
            outA.events.contains(where: {
                if case .needsIncomingPrompt = $0 { return true }
                return false
            })
        )

        let sessionB = makeSession(token: ObjectIdentifier(keepB))
        var outB = sessionB.receive(helloV2(), now: now)
        var ident = vectors.payloads.IDENT.hexData
        ident[0] = 0xBB
        let frame = AuthFrames.encode(
            AuthFrames.Frame(type: .ident, payload: ident)
        )
        outB.merge(sessionB.receive(frame, now: now))
        XCTAssertEqual(sessionB.state, .awaitingHostDecision)
        XCTAssertFalse(
            outB.events.contains(where: {
                if case .needsIncomingPrompt = $0 { return true }
                return false
            }),
            "Queued device must not emit a second prompt event"
        )
        XCTAssertEqual(incoming.queuedCount, 1)
        XCTAssertEqual(
            incoming.visiblePrompt?.sessionToken,
            ObjectIdentifier(keepA)
        )
        _ = keepA
        _ = keepB
    }

    func test_acceptIncomingOnlyTargetsVisibleSession() {
        let keepA = NSObject()
        let keepB = NSObject()
        let sessionA = makeSession(token: ObjectIdentifier(keepA))
        _ = sessionA.receive(helloV2(), now: now)
        _ = sessionA.receive(vectors.frames.IDENT.hexData, now: now)

        let sessionB = makeSession(token: ObjectIdentifier(keepB))
        _ = sessionB.receive(helloV2(), now: now)
        var ident = vectors.payloads.IDENT.hexData
        ident[0] = 0xBB
        let frame = AuthFrames.encode(
            AuthFrames.Frame(type: .ident, payload: ident)
        )
        _ = sessionB.receive(frame, now: now)

        // Accept on queued B must be a no-op; A stays visible.
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        let bogus = sessionB.acceptIncoming(now: now)
        XCTAssertEqual(bogus, .empty)
        XCTAssertEqual(sessionB.state, .awaitingHostDecision)
        XCTAssertEqual(
            incoming.visiblePrompt?.sessionToken,
            ObjectIdentifier(keepA)
        )

        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        let accepted = sessionA.acceptIncoming(now: now)
        XCTAssertEqual(sessionA.state, .offered)
        XCTAssertFalse(accepted.closeConnection)
        // After A accepted, B is promoted to visible in policy.
        XCTAssertEqual(
            incoming.visiblePrompt?.sessionToken,
            ObjectIdentifier(keepB)
        )
        _ = keepA
        _ = keepB
    }

    func test_queuedSessionTimeoutReturnsBusyNotVisibleExpiry() {
        let keepA = NSObject()
        let keepB = NSObject()
        let sessionA = makeSession(token: ObjectIdentifier(keepA))
        _ = sessionA.receive(helloV2(), now: now)
        _ = sessionA.receive(vectors.frames.IDENT.hexData, now: now)

        let sessionB = makeSession(token: ObjectIdentifier(keepB))
        _ = sessionB.receive(helloV2(), now: now)
        var ident = vectors.payloads.IDENT.hexData
        ident[0] = 0xBB
        let frame = AuthFrames.encode(
            AuthFrames.Frame(type: .ident, payload: ident)
        )
        _ = sessionB.receive(frame, now: now)

        // Queue wait is 90s; at +91s B times out while A is still visible.
        let timed = sessionB.tick(now: now + 91_000_000_000)
        XCTAssertTrue(timed.closeConnection)
        XCTAssertEqual(
            timed.framesToSend.last.map { [UInt8]($0) },
            herrBytes(code: 0x0008)
        )
        // A remains the visible prompt.
        XCTAssertEqual(
            incoming.visiblePrompt?.sessionToken,
            ObjectIdentifier(keepA)
        )
        _ = keepA
        _ = keepB
    }

    // MARK: - B3

    func test_qrProofWrongProofDoesNotConsumeToken() throws {
        let qid = Data(repeating: 0xAA, count: 8)
        let token = Data(repeating: 0xBB, count: 16)
        let qrStore = QrPairingSessionStore(crypto: crypto)
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = qrStore.create(now: now)

        let session = makeSession(qrSessions: qrStore)
        _ = pairedPending(session: session)
        let bad = AuthFrames.encode(
            AuthFrames.Frame(
                type: .qrProof,
                payload: AuthFrames.QrProof(
                    qid: qid,
                    proof: Data(repeating: 0x01, count: 32)
                ).encode()!
            )
        )
        let out = session.receive(bad, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(
            out.framesToSend.last.map { [UInt8]($0) },
            herrBytes(code: 0x000A)
        )
        XCTAssertNotNil(
            qrStore.peekActive(now: now),
            "Wrong proof must not burn the single-use QR session"
        )

        // A second session can still redeem the same QR after a good proof.
        policy.clearPending(session: session.sessionToken)
        policy.openWindow(now: now)
        let session2 = makeSession(qrSessions: qrStore)
        _ = pairedPending(session: session2)
        let key = PairingCrypto.qrKey(
            crypto: crypto,
            qrToken: token,
            nonceC: vectors.ids.nonceC.hexData,
            nonceH: vectors.ids.nonceH.hexData
        )
        let proof = PairingCrypto.qrProof(
            crypto: crypto,
            qrKey: key,
            transcript: vectors.derived.transcript.hexData,
            qid: qid,
            deviceId: vectors.ids.deviceId.hexData
        )
        let good = AuthFrames.encode(
            AuthFrames.Frame(
                type: .qrProof,
                payload: AuthFrames.QrProof(qid: qid, proof: proof).encode()!
            )
        )
        let ok = session2.receive(good, now: now)
        _ = completeTransport(session2)
        XCTAssertTrue(session2.canReceiveVideo)
        XCTAssertFalse(ok.closeConnection)
        XCTAssertNil(qrStore.active)
    }

    func test_qrProofUsesLivePanelOptions() throws {
        let qid = Data(repeating: 0xAA, count: 8)
        let token = Data(repeating: 0xBB, count: 16)
        let qrStore = QrPairingSessionStore(crypto: crypto)
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = qrStore.create(now: now)

        let session = makeSession(qrSessions: qrStore)
        _ = pairedPending(session: session)
        session.qrApprovalPermission = .control
        session.qrApprovalRemember = false
        session.startStreamingImmediately = false

        let key = PairingCrypto.qrKey(
            crypto: crypto,
            qrToken: token,
            nonceC: vectors.ids.nonceC.hexData,
            nonceH: vectors.ids.nonceH.hexData
        )
        let proof = PairingCrypto.qrProof(
            crypto: crypto,
            qrKey: key,
            transcript: vectors.derived.transcript.hexData,
            qid: qid,
            deviceId: vectors.ids.deviceId.hexData
        )
        let frame = AuthFrames.encode(
            AuthFrames.Frame(
                type: .qrProof,
                payload: AuthFrames.QrProof(qid: qid, proof: proof).encode()!
            )
        )
        _ = session.receive(frame, now: now)
        _ = completeTransport(session)
        XCTAssertTrue(session.canReceiveVideo)
        XCTAssertEqual(session.permission, .control)
        XCTAssertNil(try store.get(deviceId: vectors.ids.deviceId.hexData))
        XCTAssertFalse(session.startStreamingImmediately)
    }

    // MARK: - Helpers


    @discardableResult
    private func completeTransport(_ session: HostSession) -> HostSessionOutput {
        var out = HostSessionOutput()
        var usedKeyConfirm = false
        if session.state == .awaitingKeyConfirm {
            usedKeyConfirm = true
            out.merge(
                session.receive(transport.frames.KEY_CONFIRM.hexData, now: now)
            )
        }
        if session.state == .awaitingCryptoAck {
            let payload: Data
            if usedKeyConfirm {
                payload = transport.aead.reconnectCryptoOnDevicePayload.hexData
            } else {
                payload = transport.aead.cryptoOnDevicePayload.hexData
            }
            out.merge(
                session.receive(
                    AuthFrames.encode(
                        AuthFrames.Frame(type: .cryptoOn, payload: payload)
                    ),
                    now: now
                )
            )
        }
        return out
    }

    private func makeSession(
        token: ObjectIdentifier = ObjectIdentifier(NSObject()),
        qrSessions: QrPairingSessionStore? = nil
    ) -> HostSession {
        HostSession(
            remoteAddress: "10.0.0.5",
            transport: .wifi,
            sessionToken: token,
            identity: identity,
            crypto: crypto,
            aead: crypto,
            store: store,
            policy: policy,
            incoming: incoming,
            qrSessions: qrSessions,
            now: now
        )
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

    private func pairedPending(session: HostSession) -> HostSession {
        policy.openWindow(now: now)
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV2(), now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        _ = session.receive(vectors.frames.REVEAL.hexData, now: now)
        XCTAssertEqual(session.state, .pendingApproval)
        return session
    }

    private func herrBytes(code: UInt16) -> [UInt8] {
        [UInt8](Handshake.encodeReply(.error(code: code)))
    }
}

private extension HostSessionOutput {
    mutating func merge(_ other: HostSessionOutput) {
        framesToSend.append(contentsOf: other.framesToSend)
        events.append(contentsOf: other.events)
        touches.append(contentsOf: other.touches)
        closeConnection = closeConnection || other.closeConnection
    }
}
