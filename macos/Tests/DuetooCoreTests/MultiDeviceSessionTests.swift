import XCTest
@testable import DuetooCore
import DuetooCrypto

/// Mostafa hand-test regressions: multi-device pairing + QR + streaming.
final class MultiDeviceSessionTests: XCTestCase {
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

    /// Symptom 1: phone already streaming; MatePad unknown must surface prompt.
    func test_secondUnknownWhileFirstStreamingEmitsIncomingPrompt() {
        let keepA = NSObject()
        let keepB = NSObject()
        let sessionA = pairToStreaming(
            token: ObjectIdentifier(keepA),
            address: "10.0.0.8"
        )
        _ = completeTransport(sessionA)
        XCTAssertTrue(sessionA.canReceiveVideo)

        let sessionB = makeSession(
            token: ObjectIdentifier(keepB),
            address: "10.0.0.9"
        )
        _ = sessionB.receive(helloV2(), now: now)
        var ident = vectors.payloads.IDENT.hexData
        ident[0] = 0xCC
        let outB = sessionB.receive(
            AuthFrames.encode(AuthFrames.Frame(type: .ident, payload: ident)),
            now: now
        )
        XCTAssertEqual(sessionB.state, .awaitingHostDecision)
        XCTAssertTrue(
            outB.events.contains(where: {
                if case .needsIncomingPrompt = $0 { return true }
                return false
            }),
            "Second device must show Mac incoming popup, not hang"
        )
        XCTAssertFalse(outB.closeConnection)
        _ = keepA
        _ = keepB
    }

    /// Symptom 1 variant: leftover QR with closed window must not HERR busy.
    func test_qrActiveClosedWindowDoesNotRejectWithBusy() {
        let qrStore = QrPairingSessionStore(crypto: crypto)
        crypto.enqueueRandom(Data(repeating: 0xAA, count: 8))
        crypto.enqueueRandom(Data(repeating: 0xBB, count: 16))
        _ = qrStore.create(now: now)
        XCTAssertFalse(policy.windowSnapshot(now: now).isOpen)
        XCTAssertNotNil(qrStore.peekActive(now: now))

        let session = makeSession(qrSessions: qrStore)
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV2(), now: now)
        let out = session.receive(vectors.frames.IDENT.hexData, now: now)
        XCTAssertNotEqual(
            out.framesToSend.last.map { [UInt8]($0) },
            herrBytes(code: 0x0008),
            "QR active + closed window must not busy-reject"
        )
        XCTAssertTrue(
            session.state == .offered || session.state == .awaitingHostDecision,
            "Must proceed to offer or incoming prompt, got \(session.state)"
        )
    }

    /// Symptom 2: REVEAL+QR_PROOF in one packet must approve without code panel.
    func test_revealAndQrProofSameReceiveDoesNotNeedCodePanel() {
        let qid = Data(repeating: 0xAA, count: 8)
        let token = Data(repeating: 0xBB, count: 16)
        let qrStore = QrPairingSessionStore(crypto: crypto)
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = qrStore.create(now: now)

        policy.openWindow(now: now)
        let session = makeSession(qrSessions: qrStore)
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV2(), now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        XCTAssertEqual(session.state, .offered)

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
        var blob = vectors.frames.REVEAL.hexData
        blob.append(
            AuthFrames.encode(
                AuthFrames.Frame(
                    type: .qrProof,
                    payload: AuthFrames.QrProof(qid: qid, proof: proof).encode()!
                )
            )
        )
        var out = session.receive(blob, now: now)
        out.merge(completeTransport(session))
        XCTAssertTrue(session.canReceiveVideo, "QR one-shot must reach streaming")
        XCTAssertFalse(
            out.events.contains(where: {
                if case .needsPairingPanel = $0 { return true }
                return false
            }),
            "QR path must not open typed-code panel"
        )
        XCTAssertTrue(
            out.events.contains(where: {
                if case .authenticated = $0 { return true }
                return false
            })
        )
    }

    /// Symptom 3: second session streams while first already receiving video.
    func test_secondAuthenticatedSessionCanReceiveVideoWhileFirstStreams() {
        let keepA = NSObject()
        let sessionA = pairToStreaming(
            token: ObjectIdentifier(keepA),
            address: "10.0.0.8"
        )
        _ = completeTransport(sessionA)
        XCTAssertTrue(sessionA.canReceiveVideo)

        // remember:false on A so B can reuse golden vectors (mutating deviceId
        // would break IDENT commit vs REVEAL). Distinct deviceIds are covered
        // by test_secondUnknownWhileFirstStreamingEmitsIncomingPrompt.
        policy.openWindow(now: now)
        let sessionB = makeSession(address: "10.0.0.10")
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = sessionB.receive(helloV2(), now: now)
        _ = sessionB.receive(vectors.frames.IDENT.hexData, now: now)
        _ = sessionB.receive(vectors.frames.REVEAL.hexData, now: now)
        let done = sessionB.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .viewOnly,
            remember: false,
            now: now
        )
        XCTAssertEqual(done.result, .accepted)
        _ = completeTransport(sessionB)
        XCTAssertTrue(sessionB.canReceiveVideo)
        XCTAssertTrue(sessionA.canReceiveVideo)
        XCTAssertEqual(
            AutoStartPolicy.decide(
                trigger: .codeOrQrApproved,
                startStreamingImmediately: true,
                isStreaming: true
            ),
            .none,
            "Host must not restart capture; existing stream serves new session"
        )
        _ = keepA
    }

    // MARK: - Helpers

    private func pairToStreaming(
        token: ObjectIdentifier,
        address: String
    ) -> HostSession {
        policy.openWindow(now: now)
        let session = makeSession(token: token, address: address)
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV2(), now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        _ = session.receive(vectors.frames.REVEAL.hexData, now: now)
        let outcome = session.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .viewOnly,
            remember: false,
            now: now
        )
        XCTAssertEqual(outcome.result, .accepted)
        _ = completeTransport(session)
        XCTAssertTrue(session.canReceiveVideo)
        return session
    }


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
        address: String = "10.0.0.5",
        qrSessions: QrPairingSessionStore? = nil
    ) -> HostSession {
        HostSession(
            remoteAddress: address,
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
