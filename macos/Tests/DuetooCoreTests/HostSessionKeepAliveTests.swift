import XCTest
@testable import DuetooCore
import DuetooCrypto

/// Spec 020 S3 / T-S10: HostSession.tick emits sealed DISPLAY_MODE after 2 s idle.
final class HostSessionKeepAliveTests: XCTestCase {
    private var crypto: ScriptedCrypto!
    private var vectors: PairingVectors!
    private var transport: TransportVectors!
    private var store: InMemoryTrustedDeviceStore!
    private var policy: PairingPolicy!
    private var identity: HostIdentity!
    private let now: UInt64 = 1_000_000_000

    override func setUpWithError() throws {
        vectors = try PairingVectorLoader.load()
        transport = try TransportVectorLoader.load()
        crypto = ScriptedCrypto()
        store = InMemoryTrustedDeviceStore()
        policy = PairingPolicy()
        identity = HostIdentity(
            hostId: vectors.ids.hostId.hexData,
            privateKey: vectors.keys.hostPriv.hexData,
            publicKey: vectors.keys.hostPub.hexData,
            hostName: vectors.ids.hostName
        )
    }

    func test_tickEmitsSealedDisplayModeAfterTwoSecondsIdle() {
        let session = makeStreaming()
        session.noteOutbound(now: now)

        let early = session.tick(now: now + HostKeepAlivePolicy.idleNanos - 1)
        XCTAssertTrue(early.framesToSend.isEmpty)

        let out = session.tick(now: now + HostKeepAlivePolicy.idleNanos)
        XCTAssertEqual(out.framesToSend.count, 1)
        guard case .frame(let decoded, _) = AuthFrames.decode(out.framesToSend[0]) else {
            return XCTFail("expected DISPLAY_MODE keepalive")
        }
        XCTAssertEqual(decoded.type, .displayMode)
    }

    func test_activityWithinIdleSuppressesKeepAlive() {
        let session = makeStreaming()
        session.noteOutbound(now: now)
        _ = session.tick(now: now + HostKeepAlivePolicy.idleNanos)
        let again = session.tick(now: now + HostKeepAlivePolicy.idleNanos + 500_000_000)
        XCTAssertTrue(again.framesToSend.isEmpty)
    }

    func test_beforeCryptoReadyNoKeepAlive() {
        policy.openWindow(now: now)
        let session = HostSession(
            remoteAddress: "10.0.0.8",
            transport: .wifi,
            sessionToken: ObjectIdentifier(NSObject()),
            identity: identity,
            crypto: crypto,
            aead: crypto,
            store: store,
            policy: policy,
            now: now
        )
        let out = session.tick(now: now + HostKeepAlivePolicy.idleNanos * 2)
        XCTAssertTrue(out.framesToSend.isEmpty)
    }

    private func makeStreaming() -> HostSession {
        policy.openWindow(now: now)
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        let session = HostSession(
            remoteAddress: "10.0.0.9",
            transport: .wifi,
            sessionToken: ObjectIdentifier(NSObject()),
            identity: identity,
            crypto: crypto,
            aead: crypto,
            store: store,
            policy: policy,
            now: now
        )
        let hello = Handshake.encodeHello(HelloMessage(
            version: 3, widthPx: 2560, heightPx: 1600, densityDpi: 280,
            profiles: [AvcProfile(profile: 100, level: 40)]
        ))
        _ = session.receive(hello, now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        _ = session.receive(vectors.frames.REVEAL.hexData, now: now)
        _ = session.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .control,
            remember: false,
            now: now
        )
        let output = session.receive(
            AuthFrames.encode(AuthFrames.Frame(
                type: .cryptoOn,
                payload: transport.aead.cryptoOnDevicePayload.hexData
            )),
            now: now
        )
        XCTAssertTrue(session.canReceiveVideo, "\(output)")
        XCTAssertEqual(session.state, .streaming)
        return session
    }
}
