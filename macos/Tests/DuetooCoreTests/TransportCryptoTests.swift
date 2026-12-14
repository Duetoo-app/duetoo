import XCTest
@testable import DuetooCore
import DuetooCrypto

final class TransportCryptoTests: XCTestCase {
    private var crypto: ScriptedCrypto!
    private var vectors: TransportVectors!

    override func setUpWithError() throws {
        crypto = ScriptedCrypto()
        vectors = try TransportVectorLoader.load()
    }

    func test_firstPairKeyScheduleMatchesFixture() {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData
        )
        XCTAssertEqual(kRoot, vectors.derived.kRootFirstPair.hexData)
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        XCTAssertEqual(
            schedule.keyHostToDevice,
            vectors.derived.keyHostToDevice.hexData
        )
        XCTAssertEqual(
            schedule.keyDeviceToHost,
            vectors.derived.keyDeviceToHost.hexData
        )
        XCTAssertEqual(
            schedule.nonceSaltHostToDevice,
            vectors.derived.nonceSaltHostToDevice.hexData
        )
        XCTAssertEqual(
            schedule.nonceSaltDeviceToHost,
            vectors.derived.nonceSaltDeviceToHost.hexData
        )
    }

    func test_reconnectKeyScheduleMatchesFixture() throws {
        let z = try crypto.sharedSecret(
            privateKey: vectors.keys.ephHPriv.hexData,
            peerPublicKey: vectors.keys.ephCPub.hexData
        )
        XCTAssertEqual(z, vectors.keys.ecdhZ.hexData)
        let kRoot = TransportCrypto.rootFromReconnectEcdh(
            crypto: crypto,
            sharedZ: z,
            nonceC: vectors.ids.nonceC.hexData,
            nonceH: vectors.ids.nonceH.hexData,
            deviceId: vectors.ids.deviceId.hexData,
            hostId: vectors.ids.hostId.hexData
        )
        XCTAssertEqual(kRoot, vectors.derived.kRootReconnect.hexData)
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        XCTAssertEqual(
            schedule.keyHostToDevice,
            vectors.derived.reconnectKeyHostToDevice.hexData
        )
        XCTAssertEqual(
            schedule.keyDeviceToHost,
            vectors.derived.reconnectKeyDeviceToHost.hexData
        )
    }

    func test_sealOpenVidfAndTouchFixtures() throws {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: true
        )
        let device = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: false
        )

        let sealedVid = try host.seal(
            kind: .video,
            plaintext: vectors.plaintexts.vidfAnnexB.hexData
        )
        XCTAssertEqual(sealedVid.nonce, vectors.aead.vidfNonce0.hexData)
        XCTAssertEqual(
            sealedVid.ciphertextAndTag,
            vectors.aead.vidfCiphertextAndTag.hexData
        )
        let frame = EncryptedRecord.encodeVideo(
            nonce: sealedVid.nonce,
            ciphertextAndTag: sealedVid.ciphertextAndTag
        )
        XCTAssertEqual(frame, vectors.frames.VIDF_ENCRYPTED.hexData)

        switch EncryptedRecord.decode(frame) {
        case .video(let nonce, let ct, _):
            let plain = try device.open(
                kind: .video,
                nonce: nonce,
                ciphertextAndTag: ct
            )
            XCTAssertEqual(plain, vectors.plaintexts.vidfAnnexB.hexData)
        default:
            XCTFail("expected video")
        }

        let sealedTouch = try device.seal(
            kind: .touch,
            plaintext: vectors.plaintexts.touch13.hexData
        )
        XCTAssertEqual(sealedTouch.nonce, vectors.aead.touchNonce0.hexData)
        XCTAssertEqual(
            sealedTouch.ciphertextAndTag,
            vectors.aead.touchCiphertextAndTag.hexData
        )
        let etch = EncryptedRecord.encodeTouch(
            nonce: sealedTouch.nonce,
            ciphertextAndTag: sealedTouch.ciphertextAndTag
        )
        XCTAssertEqual(etch, vectors.frames.ETCH_ENCRYPTED.hexData)
        switch EncryptedRecord.decode(etch) {
        case .touch(let nonce, let ct, _):
            let plain = try host.open(
                kind: .touch,
                nonce: nonce,
                ciphertextAndTag: ct
            )
            XCTAssertEqual(plain, vectors.plaintexts.touch13.hexData)
        default:
            XCTFail("expected touch")
        }
    }

    func test_tamperBitFlipFailsClosed() throws {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: true
        )
        let device = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: false
        )
        let sealed = try host.seal(
            kind: .video,
            plaintext: vectors.plaintexts.vidfAnnexB.hexData
        )
        // Flip a tag byte (not ciphertext) — auth must fail closed.
        var flipped = Data(sealed.ciphertextAndTag)
        let last = flipped.index(before: flipped.endIndex)
        flipped[last] ^= 0x01
        do {
            _ = try device.open(
                kind: .video,
                nonce: sealed.nonce,
                ciphertextAndTag: flipped
            )
            XCTFail("tamper should fail open")
        } catch let error as TransportCryptoError {
            XCTAssertEqual(error, .openFailed)
        }
    }

    func test_wrongKeyFailsOpen() throws {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        var bad = schedule
        bad.keyHostToDevice = Data(repeating: 9, count: 32)
        let host = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: true
        )
        let device = SessionCryptoState(
            schedule: bad,
            aead: crypto,
            roleIsHost: false
        )
        let sealed = try host.seal(
            kind: .video,
            plaintext: vectors.plaintexts.vidfAnnexB.hexData
        )
        do {
            _ = try device.open(
                kind: .video,
                nonce: sealed.nonce,
                ciphertextAndTag: sealed.ciphertextAndTag
            )
            XCTFail("wrong key should fail open")
        } catch {
            XCTAssertTrue(true)
        }
    }

    func test_replayNonceRejected() throws {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: true
        )
        let device = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: false
        )
        let first = try host.seal(
            kind: .video,
            plaintext: vectors.plaintexts.vidfAnnexB.hexData
        )
        _ = try device.open(
            kind: .video,
            nonce: first.nonce,
            ciphertextAndTag: first.ciphertextAndTag
        )
        // Replay same ciphertext/nonce after counter advanced.
        do {
            _ = try device.open(
                kind: .video,
                nonce: first.nonce,
                ciphertextAndTag: first.ciphertextAndTag
            )
            XCTFail("replay should fail")
        } catch {
            XCTAssertTrue(true)
        }
    }

    func test_cryptoOnAndKeyFramesMatchFixture() {
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(
                    type: .cryptoOn,
                    payload: TransportFrames.CryptoOn(
                        role: TransportFrames.roleHost
                    ).encode()
                )
            ),
            vectors.frames.CRYPTO_ON_HOST.hexData
        )
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(
                    type: .cryptoOn,
                    payload: TransportFrames.CryptoOn(
                        role: TransportFrames.roleDevice
                    ).encode()
                )
            ),
            vectors.frames.CRYPTO_ON_DEVICE.hexData
        )
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(
                    type: .keyOffer,
                    payload: vectors.keys.ephHPub.hexData
                )
            ),
            vectors.frames.KEY_OFFER.hexData
        )
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(
                    type: .keyConfirm,
                    payload: vectors.keys.ephCPub.hexData
                )
            ),
            vectors.frames.KEY_CONFIRM.hexData
        )
    }

    func test_permissionUpdateSealedMatchesFixture() throws {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(
            schedule: schedule,
            aead: crypto,
            roleIsHost: true
        )
        // Consume video counter 0 first so permission uses nonce 1.
        _ = try host.seal(
            kind: .video,
            plaintext: vectors.plaintexts.vidfAnnexB.hexData
        )
        let sealed = try host.seal(
            kind: .control,
            plaintext: vectors.plaintexts.permissionUpdate.hexData,
            dautType: AuthFrames.FrameType.permissionUpdate.rawValue
        )
        XCTAssertEqual(sealed.nonce, vectors.aead.permissionNonce1.hexData)
        XCTAssertEqual(
            sealed.ciphertextAndTag,
            vectors.aead.permissionCiphertextAndTag.hexData
        )
        let payload = EncryptedRecord.encodeSealedDautPayload(
            nonce: sealed.nonce,
            ciphertextAndTag: sealed.ciphertextAndTag
        )
        let frame = AuthFrames.encode(
            AuthFrames.Frame(type: .permissionUpdate, payload: payload)
        )
        XCTAssertEqual(
            frame,
            vectors.frames.PERMISSION_UPDATE_ENCRYPTED.hexData
        )
    }
}
