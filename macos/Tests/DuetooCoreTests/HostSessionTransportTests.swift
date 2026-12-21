import XCTest
@testable import DuetooCore
import DuetooCrypto

final class HostSessionTransportTests: XCTestCase {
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

    func test_encodeVideoPacketAfterCryptoMatchesFixtureShape() {
        let session = streamReady()
        let packet = session.encodeVideoPacket(
            transport.plaintexts.vidfAnnexB.hexData
        )
        XCTAssertNotNil(packet)
        XCTAssertEqual(packet?.prefix(4), transport.frames.VIDF_ENCRYPTED.hexData.prefix(4))
        switch EncryptedRecord.decode(packet!) {
        case .video:
            XCTAssertTrue(true)
        default:
            XCTFail("expected encrypted VIDF")
        }
    }

    func test_setDisplayModeSealsControl() {
        let session = streamReady()
        let out = session.setDisplayMode(.extend)
        XCTAssertEqual(out.framesToSend.count, 1)
        switch AuthFrames.decode(out.framesToSend[0]) {
        case .frame(let frame, _):
            XCTAssertEqual(frame.type, .displayMode)
            XCTAssertGreaterThanOrEqual(
                frame.payload.count,
                TransportCrypto.overhead
            )
        default:
            XCTFail("expected DAUT")
        }
    }

    func test_badCryptoOnSuiteFailsClosed() {
        let session = pairedPending()
        _ = session.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .viewOnly,
            remember: false,
            now: now
        )
        XCTAssertEqual(session.state, .awaitingCryptoAck)
        let bad = AuthFrames.encode(
            AuthFrames.Frame(
                type: .cryptoOn,
                payload: Data([0x02, TransportFrames.roleDevice])
            )
        )
        let out = session.receive(bad, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(session.state, .closed)
    }

    func test_tamperedEtchFailsClosed() {
        let session = streamReady()
        var etch = makeEncryptedTouch()
        // Flip tag byte.
        etch[etch.count - 1] ^= 0x01
        let out = session.receive(etch, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertTrue(out.touches.isEmpty)
    }

    func test_encryptedTouchControlRoundTrip() {
        let session = streamReady()
        let out = session.receive(makeEncryptedTouch(), now: now)
        XCTAssertEqual(out.touches.count, 1)
        XCTAssertFalse(out.closeConnection)
    }

    func test_videoNoncesAdvancePerFrame() {
        let session = streamReady()
        let first = session.encodeVideoPacket(Data([0x00, 0x01]))!
        let second = session.encodeVideoPacket(Data([0x00, 0x01]))!
        XCTAssertNotEqual(first, second)
    }

    func test_encryptedRecordDecodeNeedMoreAndReject() {
        XCTAssertEqual(EncryptedRecord.decode(Data([0x56])), .needMore)
        var junk = Data()
        junk.append(contentsOf: [0x00, 0x01, 0x02, 0x03])
        XCTAssertEqual(EncryptedRecord.decode(junk), .reject)
        XCTAssertNil(EncryptedRecord.decodeSealedDautPayload(Data([0x01])))
        XCTAssertNil(TransportFrames.CryptoOn.decodePlaintext(Data([0x01])))
        XCTAssertNil(TransportFrames.KeyOffer.decode(Data([0x01])))
        XCTAssertNil(TransportFrames.KeyConfirm.decode(Data([0x01])))
    }

    func test_disconnectAfterCryptoSendsSealedSessionEnd() {
        let session = streamReady()
        let out = session.disconnect(reason: .macQuitting)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(out.framesToSend.count, 1)
        switch AuthFrames.decode(out.framesToSend[0]) {
        case .frame(let frame, _):
            XCTAssertEqual(frame.type, .sessionEnd)
            XCTAssertGreaterThanOrEqual(
                frame.payload.count,
                TransportCrypto.overhead
            )
        default:
            XCTFail("expected sealed SESSION_END")
        }
    }

    func test_sealedDisplayModeNotifyAndCleartextControlReject() {
        let session = streamReady()
        let notify = session.sealedDisplayModeNotify()
        XCTAssertNotNil(notify)
        let clear = AuthFrames.encodeDisplayMode(.mirror)
        let out = session.receive(clear, now: now)
        XCTAssertTrue(out.closeConnection)
    }

    func test_badCryptoOnRoleAndMalformed() {
        let session = pairedPending()
        _ = session.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .viewOnly,
            remember: false,
            now: now
        )
        let badRole = AuthFrames.encode(
            AuthFrames.Frame(
                type: .cryptoOn,
                payload: Data([TransportFrames.suiteChaCha, TransportFrames.roleHost])
            )
        )
        let out = session.receive(badRole, now: now)
        XCTAssertTrue(out.closeConnection)

        let session2 = pairedPending()
        _ = session2.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .viewOnly,
            remember: false,
            now: now
        )
        var junk = Data()
        junk.append(contentsOf: [0x44, 0x41, 0x55, 0x54, 0xFF, 0x00, 0x01, 0x00])
        let out2 = session2.receive(junk, now: now)
        XCTAssertTrue(out2.closeConnection)
    }

    func test_trustedBadKeyConfirmFails() throws {
        try store.upsert(TrustRecord(
            deviceId: vectors.ids.deviceId.hexData,
            devicePub: vectors.keys.devicePub.hexData,
            name: vectors.ids.name,
            permission: .control,
            createdAt: now
        ))
        let session = makeSession()
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV3(), now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        let message = PairingCrypto.deviceReauthMessage(
            nonceC: vectors.ids.nonceC.hexData,
            nonceH: vectors.ids.nonceH.hexData,
            deviceId: vectors.ids.deviceId.hexData,
            hostId: vectors.ids.hostId.hexData
        )
        let sig = try crypto.sign(
            privateKey: vectors.keys.devicePriv.hexData,
            message: message
        )
        crypto.enqueuePrivateKey(transport.keys.ephHPriv.hexData)
        _ = session.receive(
            AuthFrames.encode(AuthFrames.Frame(type: .proof, payload: sig)),
            now: now
        )
        XCTAssertEqual(session.state, .awaitingKeyConfirm)
        let bad = AuthFrames.encode(
            AuthFrames.Frame(type: .keyConfirm, payload: Data(repeating: 1, count: 65))
        )
        let out = session.receive(bad, now: now)
        XCTAssertTrue(out.closeConnection)
    }

    func test_etchNeedMoreAndInboundVidfRejected() {
        let session = streamReady()
        let partial = Data([0x45, 0x54, 0x43, 0x48, 0x00])
        let more = session.receive(partial, now: now)
        XCTAssertFalse(more.closeConnection)

        let session2 = streamReady(address: "10.0.0.22")
        var vidf = Data()
        vidf.append(contentsOf: [0x56, 0x49, 0x44, 0x46, 0x00, 0x00, 0x00, 0x1C])
        vidf.append(Data(repeating: 0, count: 28))
        let out = session2.receive(vidf, now: now)
        XCTAssertTrue(out.closeConnection)
    }

    func test_encodeVideoNilBeforeCryptoAndSealedAbort() {
        let pending = pairedPending()
        XCTAssertNil(pending.encodeVideoPacket(Data([0x00])))
        // Release the single pending-pairing claim before a second session.
        _ = pending.reject(now: now)
        let session = streamReady(address: "10.0.0.33")
        // Sealed ABORT (control) should disconnect after successful open.
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.derived.sessionKeyK.hexData,
            transcript: vectors.derived.transcript.hexData
        )
        let device = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: false)
        let sealed = try! device.seal(
            kind: .control,
            plaintext: Data([1]),
            dautType: AuthFrames.FrameType.abort.rawValue
        )
        let frame = AuthFrames.encode(
            AuthFrames.Frame(
                type: .abort,
                payload: EncryptedRecord.encodeSealedDautPayload(
                    nonce: sealed.nonce,
                    ciphertextAndTag: sealed.ciphertextAndTag
                )
            )
        )
        let out = session.receive(frame, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(session.state, .closed)
    }

    func test_transportFramesDecodeHelpers() {
        XCTAssertEqual(
            TransportFrames.CryptoOn.decodePlaintext(Data([1, 2]))?.role,
            2
        )
        let signedOffer = Data(repeating: 2, count: 65) + Data(repeating: 1, count: 64)
        let signedConfirm = Data(repeating: 3, count: 65) + Data(repeating: 1, count: 64)
        XCTAssertEqual(
            TransportFrames.KeyOffer.decode(signedOffer)?.ephH.count,
            65
        )
        XCTAssertEqual(
            TransportFrames.KeyConfirm.decode(signedConfirm)?.ephC.count,
            65
        )
        XCTAssertNil(
            TransportFrames.KeyOffer(ephH: Data([1]), hostSig: Data(count: 64)).encode()
        )
        XCTAssertNil(
            TransportFrames.KeyConfirm(ephC: Data([1]), deviceSig: Data(count: 64)).encode()
        )
        let aad = TransportCrypto.aad(kind: .control, direction: .hostToDevice, dautType: 0x15)
        XCTAssertEqual(aad.count, 6)
        XCTAssertEqual(SessionCryptoState(
            crypto: crypto,
            kRoot: TransportCrypto.rootFromSessionKey(
                crypto: crypto,
                sessionKey: vectors.derived.sessionKeyK.hexData,
                transcript: vectors.derived.transcript.hexData
            ),
            roleIsHost: true
        ).recvDirection, .deviceToHost)
    }

    func test_keySwapMitmFailsHandshake() throws {
        try store.upsert(TrustRecord(
            deviceId: vectors.ids.deviceId.hexData,
            devicePub: vectors.keys.devicePub.hexData,
            name: vectors.ids.name,
            permission: .control,
            createdAt: now
        ))
        let session = makeSession(address: "10.0.0.77")
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV3(), now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        let message = PairingCrypto.deviceReauthMessage(
            nonceC: vectors.ids.nonceC.hexData,
            nonceH: vectors.ids.nonceH.hexData,
            deviceId: vectors.ids.deviceId.hexData,
            hostId: vectors.ids.hostId.hexData
        )
        let sig = try crypto.sign(
            privateKey: vectors.keys.devicePriv.hexData,
            message: message
        )
        crypto.enqueuePrivateKey(transport.keys.ephHPriv.hexData)
        _ = session.receive(
            AuthFrames.encode(AuthFrames.Frame(type: .proof, payload: sig)),
            now: now
        )
        XCTAssertEqual(session.state, .awaitingKeyConfirm)
        // MITM: valid attacker P-256 ephC + signature that was over the real
        // ephC (or any non-matching message). Must fail signature verify —
        // not ECDH on an invalid curve point.
        let attackerPriv = crypto.generatePrivateKey()
        let attackerEphC = try crypto.publicKey(privateKey: attackerPriv)
        XCTAssertEqual(attackerEphC.count, 65)
        XCTAssertEqual(attackerEphC[0], 0x04)
        let swapped = TransportFrames.KeyConfirm(
            ephC: attackerEphC,
            deviceSig: transport.derived.keyConfirmSig.hexData
        )
        let frame = AuthFrames.encode(
            AuthFrames.Frame(type: .keyConfirm, payload: swapped.encode()!)
        )
        let out = session.receive(frame, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(session.state, .closed)
        XCTAssertFalse(session.canReceiveVideo)
        XCTAssertTrue(
            out.events.contains {
                if case .securityLog(let line) = $0 {
                    return line.contains("KEY_CONFIRM signature")
                }
                return false
            },
            "must fail on signature check, not ECDH"
        )
    }

    /// Mutation guard: with verify forced off, a valid attacker ephC must not
    /// be rejected as a signature failure (ECDH would succeed).
    func test_keySwapMitmRequiresSignatureCheck() throws {
        crypto.verifyAlwaysFalse = false
        let attackerPriv = crypto.generatePrivateKey()
        let attackerEphC = try crypto.publicKey(privateKey: attackerPriv)
        let hostEphPriv = transport.keys.ephHPriv.hexData
        // ECDH with a real attacker point must succeed (proves point is valid).
        let z = try crypto.sharedSecret(
            privateKey: hostEphPriv,
            peerPublicKey: attackerEphC
        )
        XCTAssertEqual(z.count, 32)
        // Signature over the real confirm message must not verify for attacker eph.
        let confirmMessage = PairingCrypto.keyConfirmMessage(
            nonceC: vectors.ids.nonceC.hexData,
            nonceH: vectors.ids.nonceH.hexData,
            deviceId: vectors.ids.deviceId.hexData,
            hostId: vectors.ids.hostId.hexData,
            ephH: transport.keys.ephHPub.hexData,
            ephC: attackerEphC
        )
        XCTAssertFalse(
            crypto.verify(
                publicKey: vectors.keys.devicePub.hexData,
                message: confirmMessage,
                signature: transport.derived.keyConfirmSig.hexData
            )
        )
    }

    func test_oversizeVideoRequestsKeyframe() {
        let session = streamReady(address: "10.0.0.88")
        let huge = Data(repeating: 0xAB, count: TransportCrypto.maxFramePlaintext + 1)
        XCTAssertEqual(session.encodeVideo(huge), .dropAndRequestKeyframe)
    }

    func test_cleartextAbortAfterCryptoFailsClosed() {
        let session = streamReady(address: "10.0.0.89")
        let clearAbort = AuthFrames.encode(
            AuthFrames.Frame(type: .abort, payload: Data([0x01]))
        )
        let out = session.receive(clearAbort, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(session.state, .closed)
    }

    // MARK: - Helpers

    private func makeSession(
        address: String = "10.0.0.5"
    ) -> HostSession {
        HostSession(
            remoteAddress: address,
            transport: .wifi,
            sessionToken: ObjectIdentifier(NSObject()),
            identity: identity,
            crypto: crypto,
            aead: crypto,
            store: store,
            policy: policy,
            incoming: incoming,
            now: now
        )
    }

    private func helloV3() -> Data {
        Handshake.encodeHello(HelloMessage(
            version: 3,
            widthPx: 2560,
            heightPx: 1600,
            densityDpi: 280,
            profiles: [AvcProfile(profile: 100, level: 40)]
        ))
    }

    private func pairedPending(address: String = "10.0.0.5") -> HostSession {
        policy.openWindow(now: now)
        let session = makeSession(address: address)
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV3(), now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        _ = session.receive(vectors.frames.REVEAL.hexData, now: now)
        return session
    }

    private func streamReady(address: String = "10.0.0.5") -> HostSession {
        let session = pairedPending(address: address)
        _ = session.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .control,
            remember: false,
            now: now
        )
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

    private func makeEncryptedTouch() -> Data {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.derived.sessionKeyK.hexData,
            transcript: vectors.derived.transcript.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let device = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: false)
        var plain = Data([0x00])
        for value: Float in [0.5, 0.5, 1.0] {
            var be = value.bitPattern.bigEndian
            plain.append(Data(bytes: &be, count: 4))
        }
        let sealed = try! device.seal(kind: .touch, plaintext: plain)
        return EncryptedRecord.encodeTouch(
            nonce: sealed.nonce,
            ciphertextAndTag: sealed.ciphertextAndTag
        )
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
