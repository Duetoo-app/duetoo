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
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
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
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: true)
        let device = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: false)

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
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: true)
        let device = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: false)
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
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        var bad = schedule
        bad.keyHostToDevice = Data(repeating: 9, count: 32)
        let host = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: true)
        let device = SessionCryptoState(
            schedule: bad,
            aead: crypto,
            roleIsHost: false,
            confirmKeys: TransportCrypto.confirmKeys(crypto: crypto, kRoot: kRoot)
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
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: true)
        let device = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: false)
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

    func test_cryptoOnAndKeyFramesMatchFixture() throws {
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(
                    type: .cryptoOn,
                    payload: vectors.aead.cryptoOnHostPayload.hexData
                )
            ),
            vectors.frames.CRYPTO_ON_HOST.hexData
        )
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(
                    type: .cryptoOn,
                    payload: vectors.aead.cryptoOnDevicePayload.hexData
                )
            ),
            vectors.frames.CRYPTO_ON_DEVICE.hexData
        )
        let offer = TransportFrames.KeyOffer(
            ephH: vectors.keys.ephHPub.hexData,
            hostSig: vectors.derived.keyOfferSig.hexData
        )
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(type: .keyOffer, payload: offer.encode()!)
            ),
            vectors.frames.KEY_OFFER.hexData
        )
        let confirm = TransportFrames.KeyConfirm(
            ephC: vectors.keys.ephCPub.hexData,
            deviceSig: vectors.derived.keyConfirmSig.hexData
        )
        XCTAssertEqual(
            AuthFrames.encode(
                AuthFrames.Frame(type: .keyConfirm, payload: confirm.encode()!)
            ),
            vectors.frames.KEY_CONFIRM.hexData
        )
        // Sealed CRYPTO_ON opens to suite‖role under confirm keys.
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
        )
        let host = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: true)
        let opened = try host.openConfirm(
            blob: vectors.aead.cryptoOnDevicePayload.hexData
        )
        XCTAssertEqual(
            opened,
            TransportFrames.CryptoOn(role: TransportFrames.roleDevice).plaintext()
        )
    }

    func test_zeroizeWipesTrafficKeys() {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
        )
        let state = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: true)
        let before = state.schedule.keyHostToDevice
        XCTAssertFalse(before.allSatisfy { $0 == 0 })
        state.zeroize()
        XCTAssertTrue(state.schedule.keyHostToDevice.allSatisfy { $0 == 0 })
        XCTAssertTrue(state.schedule.keyDeviceToHost.allSatisfy { $0 == 0 })
    }

    func test_permissionUpdateSealedMatchesFixture() throws {
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.ids.sessionKeyK.hexData,
            transcript: vectors.ids.transcript.hexData
        )
        let schedule = TransportCrypto.schedule(crypto: crypto, kRoot: kRoot)
        let host = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: true)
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
