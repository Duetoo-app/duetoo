import XCTest
@testable import DuetooCore
import DuetooCrypto

final class HostSessionTrustChangeTests: XCTestCase {
    private var crypto: ScriptedCrypto!
    private var store: InMemoryTrustedDeviceStore!
    private var policy: PairingPolicy!
    private var denylist: DeviceDenylist!
    private var broadcaster: TrustChangeBroadcaster!
    private var observer: RecordingObserver!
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
        denylist = DeviceDenylist()
        broadcaster = TrustChangeBroadcaster()
        observer = RecordingObserver()
        broadcaster.register(observer, name: "recorder")
        identity = HostIdentity(
            hostId: vectors.ids.hostId.hexData,
            privateKey: vectors.keys.hostPriv.hexData,
            publicKey: vectors.keys.hostPub.hexData,
            hostName: vectors.ids.hostName
        )
    }

    func test_forgetAndDisconnectRaisesForgottenOnceAfterDeletingTheRecord() throws {
        let session = pairAndStream(permission: .control)
        let deviceId = vectors.ids.deviceId.hexData
        XCTAssertNotNil(try store.get(deviceId: deviceId))

        let outcome = session.forgetAndDisconnect(now: now)

        XCTAssertTrue(outcome.deleted)
        XCTAssertTrue(outcome.output.closeConnection)
        XCTAssertEqual(observer.received, [.forgotten(deviceId: deviceId)])
    }

    func test_forgetAndDisconnectRaisesEvenWhenDeleteThrows() throws {
        let session = pairAndStream(permission: .control)
        let deviceId = vectors.ids.deviceId.hexData
        store.deleteFails = true

        let outcome = session.forgetAndDisconnect(now: now)

        XCTAssertFalse(outcome.deleted)
        XCTAssertTrue(outcome.output.closeConnection)
        XCTAssertEqual(observer.received, [.forgotten(deviceId: deviceId)])
    }

    func test_firstPairingRaisesNoPermissionChange() {
        _ = pairAndStream(permission: .control)
        XCTAssertTrue(observer.received.isEmpty)
    }

    func test_rePairOverExistingRecordRaisesPermissionChangeAndNewEpoch() throws {
        let deviceId = vectors.ids.deviceId.hexData
        let stale = TrustRecord(
            deviceId: deviceId,
            devicePub: vectors.keys.devicePub.hexData,
            name: vectors.ids.name,
            permission: .control,
            createdAt: 10
        )
        try store.upsert(stale)
        denylist.deny(deviceId)

        _ = pairAndStream(permission: .viewOnly)

        XCTAssertEqual(observer.received, [
            .permissionChanged(deviceId: deviceId, from: .control, to: .viewOnly)
        ])
        let current = try store.get(deviceId: deviceId)
        XCTAssertEqual(current?.createdAt, now)
        XCTAssertFalse(TrustEpochPolicy.isCurrent(stale.epoch, for: current))
    }

    func test_rePairWithSamePermissionRaisesNothingButStillRotatesEpoch() throws {
        let deviceId = vectors.ids.deviceId.hexData
        let stale = TrustRecord(
            deviceId: deviceId,
            devicePub: vectors.keys.devicePub.hexData,
            name: vectors.ids.name,
            permission: .control,
            createdAt: 10
        )
        try store.upsert(stale)
        denylist.deny(deviceId)

        _ = pairAndStream(permission: .control)

        XCTAssertTrue(observer.received.isEmpty)
        let current = try store.get(deviceId: deviceId)
        XCTAssertFalse(TrustEpochPolicy.isCurrent(stale.epoch, for: current))
    }

    private func pairAndStream(permission: DevicePermission) -> HostSession {
        policy.openWindow(now: now)
        let session = HostSession(
            remoteAddress: "10.0.0.5",
            transport: .wifi,
            sessionToken: ObjectIdentifier(NSObject()),
            identity: identity,
            crypto: crypto,
            aead: crypto,
            store: store,
            policy: policy,
            denylist: denylist,
            trustChanges: broadcaster,
            now: now
        )
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        _ = session.receive(helloV2(), now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        _ = session.receive(vectors.frames.REVEAL.hexData, now: now)
        _ = session.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: permission,
            remember: true,
            now: now
        )
        _ = completeTransport(session)
        return session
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

    private func completeTransport(_ session: HostSession) -> HostSessionOutput {
        var out = HostSessionOutput()
        if session.state == .awaitingCryptoAck {
            out.merge(
                session.receive(
                    AuthFrames.encode(AuthFrames.Frame(
                        type: .cryptoOn,
                        payload: transport.aead.cryptoOnDevicePayload.hexData
                    )),
                    now: now
                )
            )
        }
        return out
    }
}
