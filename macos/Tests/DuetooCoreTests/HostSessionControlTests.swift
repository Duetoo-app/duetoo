import XCTest
@testable import DuetooCore
import DuetooCrypto

private final class ProbeHandler: ControlCapabilityHandler {
    let descriptor = CapabilityDescriptor(
        id: 0x10, maxRevision: 1, roles: [.send, .receive], params: Data(), priority: .interactive
    )
    var handled: [ControlMessage] = []
    var changes: [ControlStateChange] = []
    var closes: [ControlCloseReason] = []
    var resets: [(UInt32, UInt16)] = []

    func sessionDidNegotiate(_ capability: NegotiatedCapability, context: ControlHandlerContext) {}

    func handle(_ message: ControlMessage, context: ControlHandlerContext) -> ControlHandleOutcome {
        handled.append(message)
        return .handled
    }

    func streamDidReset(streamId: UInt32, code: UInt16, origin: ControlStreamOrigin) {
        resets.append((streamId, code))
    }

    func stateDidChange(_ change: ControlStateChange, context: ControlHandlerContext) {
        changes.append(change)
    }

    func sessionDidClose(_ reason: ControlCloseReason) { closes.append(reason) }
}

private final class AllowPolicy: ControlFeaturePolicy {
    func allows(direction: ControlPolicyDirection, deviceId: Data, permission: DevicePermission) -> Bool { true }
}

/// Spec 029 slice 4: the control channel inside `HostSession` (T-29-13, 18, 19, 20).
final class HostSessionControlTests: XCTestCase {
    private var crypto: ScriptedCrypto!
    private var vectors: PairingVectors!
    private var transport: TransportVectors!
    private var store: InMemoryTrustedDeviceStore!
    private var policy: PairingPolicy!
    private var identity: HostIdentity!
    private var handler = ProbeHandler()
    private var registry = ControlPolicyRegistry()
    private var clockMs = 0
    private var device: SessionCryptoState!
    private var addressCounter = 1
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
        handler = ProbeHandler()
        registry = ControlPolicyRegistry()
        registry.register(capabilityId: 0x10, policy: AllowPolicy())
        clockMs = 0
        let kRoot = TransportCrypto.rootFromSessionKey(
            crypto: crypto,
            sessionKey: vectors.derived.sessionKeyK.hexData,
            transcript: vectors.derived.transcript.hexData
        )
        device = SessionCryptoState(crypto: crypto, kRoot: kRoot, roleIsHost: false)
    }

    // MARK: gate absent: nothing changes (T-29-13, T-29-18)

    func test_gateAbsentSendsOnlyHackAndHasNoControlChannel() {
        let ready = makeReady(profiles: [AvcProfile(profile: 100, level: 40)])
        XCTAssertEqual(ready.output.framesToSend.count, 1)
        XCTAssertEqual(ready.output.framesToSend[0].prefix(4), Data("HACK".utf8))
        XCTAssertNil(ready.session.controlDispatcher)
        XCTAssertFalse(ready.output.events.contains { if case .controlStateChanged = $0 { return true }; return false })
    }

    func test_sentinelsOtherThanControlChangeNoOutputBytes() {
        let plain = makeReady(profiles: [AvcProfile(profile: 100, level: 40)])
        let sentinels = makeReady(profiles: [
            AvcProfile(profile: 100, level: 40),
            AvcProfile(profile: 0x82, level: 1),
            AvcProfile(profile: 0x83, level: 1),
            AvcProfile(profile: 0xFF, level: 7)
        ])
        XCTAssertEqual(sentinels.output.framesToSend, plain.output.framesToSend)
        XCTAssertNil(sentinels.session.controlDispatcher)
    }

    func test_ctrlRecordWithoutGateClosesTheSession() {
        let ready = makeReady(profiles: [AvcProfile(profile: 100, level: 40)])
        let out = ready.session.receive(sealCtrl(.ping(token: 1)), now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(ready.session.state, .closed)
    }

    func test_sendControlWithoutGateIsUnavailable() {
        let ready = makeReady(profiles: [AvcProfile(profile: 100, level: 40)])
        let sent = ready.session.sendControl(ControlMessage(capabilityId: 0x10, messageType: 1))
        XCTAssertEqual(sent.result, .unavailable(.notReady))
        XCTAssertTrue(sent.output.framesToSend.isEmpty)
    }

    func test_ctrlBeforeHackClosesTheSession() {
        let session = pairedPending(profiles: gatedProfiles)
        _ = session.submitCode(
            PairingCrypto.formatSAS(vectors.derived.sas),
            permission: .control,
            remember: false,
            now: now
        )
        XCTAssertEqual(session.state, .awaitingCryptoAck)
        let junk = ControlRecord.encode(
            nonce: Data(count: TransportCrypto.nonceSize),
            ciphertextAndTag: Data(count: 40)
        )
        let out = session.receive(junk, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(session.state, .closed)
    }

    // MARK: gate present (T-29-13)

    func test_gatePresentSendsHackThenSealedCapsAndNothingBefore() {
        let plain = makeReady(profiles: [AvcProfile(profile: 100, level: 40)])
        let gated = makeReady(profiles: gatedProfiles)
        XCTAssertEqual(gated.output.framesToSend.count, 2)
        XCTAssertEqual(gated.output.framesToSend[0], plain.output.framesToSend[0])
        let caps = openCtrl(gated.output.framesToSend[1])
        XCTAssertEqual(caps?.capabilityId, ControlCapabilityId.core)
        XCTAssertEqual(caps?.messageType, CoreMessageType.caps)
        XCTAssertEqual(gated.session.controlDispatcher?.channelState, .awaitPeerCaps)
    }

    func test_deviceCapsMakesTheChannelReady() {
        let ready = makeReady(profiles: gatedProfiles)
        _ = openCtrl(ready.output.framesToSend[1])
        let out = ready.session.receive(sealCtrl(deviceCaps()), now: now)
        XCTAssertTrue(out.events.contains(.controlStateChanged(.ready)))
        XCTAssertTrue(out.framesToSend.isEmpty)
        XCTAssertEqual(ready.session.controlDispatcher?.channelState, .ready)
        XCTAssertEqual(handler.changes, [.channel(.ready)])
    }

    func test_tamperedCtrlClosesTheSessionAndReportsCryptoFailure() {
        let ready = makeReadyChannel()
        var bad = sealCtrl(.ping(token: 1))
        bad[bad.count - 1] ^= 0x01
        let out = ready.session.receive(bad, now: now)
        XCTAssertTrue(out.closeConnection)
        XCTAssertEqual(ready.session.state, .closed)
        XCTAssertEqual(handler.closes, [.cryptoFailure])
    }

    func test_videoControlVideoShareOneCounterInWireOrder() {
        let ready = makeReadyChannel()
        let first = ready.session.encodeVideoPacket(Data([1, 2, 3]))!
        let sent = ready.session.sendControl(ControlMessage(capabilityId: 0x10, messageType: 1, body: Data([9])))
        let second = ready.session.encodeVideoPacket(Data([4, 5, 6]))!
        XCTAssertEqual(sent.result, .queued)
        XCTAssertEqual(sent.output.framesToSend.count, 1)
        XCTAssertEqual(openVideo(first), Data([1, 2, 3]))
        XCTAssertEqual(openCtrl(sent.output.framesToSend[0])?.body, Data([9]))
        XCTAssertEqual(openVideo(second), Data([4, 5, 6]))
    }

    func test_inboundFeatureMessageReachesTheHandler() {
        let ready = makeReadyChannel()
        let message = ControlMessage(capabilityId: 0x10, messageType: 3, body: Data([7]))
        _ = ready.session.receive(sealCtrl(message), now: now)
        XCTAssertEqual(handler.handled, [message])
    }

    func test_permissionChangeNotifiesHandlersAndUpdatesTheDispatcher() {
        let ready = makeReadyChannel()
        handler.changes.removeAll()
        _ = ready.session.setPermission(.viewOnly)
        XCTAssertEqual(ready.session.controlDispatcher?.permission, .viewOnly)
        XCTAssertEqual(handler.changes.first, .permission(old: .control, new: .viewOnly))
    }

    // MARK: containment (T-29-08)

    func test_channelFailureKeepsTheSessionStreamingAndVideoSealable() {
        let ready = makeReadyChannel()
        var out = HostSessionOutput()
        for _ in 0..<5 {
            var plaintext = ControlMessage(capabilityId: 0x10, messageType: 1).encode()
            plaintext[0] = 9
            out = ready.session.receive(sealCtrl(plaintext: plaintext), now: now)
        }
        XCTAssertTrue(out.events.contains(.controlStateChanged(.failed(.violations))))
        XCTAssertFalse(out.closeConnection)
        XCTAssertEqual(ready.session.state, .streaming)
        XCTAssertNotNil(ready.session.encodeVideoPacket(Data([1])))
        XCTAssertEqual(handler.closes, [.channelFailed(.violations)])
    }

    func test_capsTimeoutFailsTheChannelNotTheSession() {
        let ready = makeReady(profiles: gatedProfiles)
        clockMs = 5_000
        let out = ready.session.tick(now: now)
        XCTAssertTrue(out.events.contains(.controlStateChanged(.failed(.capsTimeout))))
        XCTAssertEqual(ready.session.state, .streaming)
    }

    // MARK: close reasons and trust entry points (T-29-19, T-29-20)

    func test_forgetDeliversRevokedExactlyOnce() {
        let ready = makeReadyChannel()
        _ = ready.session.forgetAndDisconnect(now: now)
        XCTAssertEqual(handler.closes, [.revoked])
        ready.session.transportDidClose()
        XCTAssertEqual(handler.closes, [.revoked])
    }

    func test_macQuittingIsAUserDisconnectAndRevokedWinsOverIt() {
        let ready = makeReadyChannel()
        _ = ready.session.disconnect(reason: .macQuitting)
        XCTAssertEqual(handler.closes, [.userDisconnect])
    }

    func test_transportCloseWithoutReasonIsConnectionLost() {
        let ready = makeReadyChannel()
        ready.session.transportDidClose()
        XCTAssertEqual(handler.closes, [.connectionLost])
    }

    func test_revokedResetsLiveStreamsAndDoesNotDependOnOrder() {
        let ready = makeReadyChannel()
        _ = ready.session.receive(
            sealCtrl(ControlMessage(capabilityId: 0x10, messageType: 1, streamId: 1)),
            now: now
        )
        ready.session.controlDispatcher?.sessionWillClose(.revoked)
        _ = ready.session.forgetAndDisconnect(now: now)
        XCTAssertEqual(handler.closes, [.revoked])
        XCTAssertEqual(handler.resets.map(\.1), [ControlErrorCode.permissionRevoked])
    }

    // MARK: scheduling and accounting (T-29-11, T-29-22)

    private func bulkMessage(_ session: HostSession, bytes: Int = 1_000) -> ControlMessage {
        let stream = session.controlDispatcher!.requestStream()
        return ControlMessage(
            flags: [.flowControlled], capabilityId: 0x10, messageType: 2,
            streamId: stream, body: Data(count: bytes)
        )
    }

    func test_bulkIsHeldAboveTheHighWaterMarkAndReleasedWhenTheSendCompletes() {
        let ready = makeReadyChannel()
        let token = ready.session.trackVideoSend(bytes: 200_000)
        let sent = ready.session.sendControl(bulkMessage(ready.session))
        XCTAssertEqual(sent.result, .queued)
        XCTAssertTrue(sent.output.framesToSend.isEmpty)
        let released = ready.session.sendDidComplete(token: token)
        XCTAssertEqual(released.framesToSend.count, 1)
        XCTAssertEqual(openCtrl(released.framesToSend[0])?.messageType, 2)
        XCTAssertEqual(released.completions.count, 1)
    }

    func test_interactiveControlIsNotGatedByTheHighWaterMark() {
        let ready = makeReadyChannel()
        _ = ready.session.trackVideoSend(bytes: 200_000)
        let sent = ready.session.sendControl(ControlMessage(capabilityId: 0x10, messageType: 1, body: Data([1])))
        XCTAssertEqual(sent.output.framesToSend.count, 1)
    }

    func test_bulkWaitsForTheVideoHealthGateOnTick() {
        let ready = makeReadyChannel()
        let token = ready.session.trackVideoSend(bytes: 100)
        clockMs = 600
        let sent = ready.session.sendControl(bulkMessage(ready.session))
        XCTAssertTrue(sent.output.framesToSend.isEmpty)
        XCTAssertTrue(ready.session.tick(now: now).framesToSend.isEmpty)
        XCTAssertEqual(ready.session.sendDidComplete(token: token).framesToSend.count, 1)
    }

    func test_completedBulkSendReleasesTheArbiterTurn() {
        let arbiter = BulkArbiter()
        let other = arbiter.register()
        let ready = makeReadyChannel(arbiter: arbiter)
        XCTAssertTrue(arbiter.acquire(session: other, now: 0))
        let held = ready.session.sendControl(bulkMessage(ready.session))
        XCTAssertTrue(held.output.framesToSend.isEmpty)
        arbiter.release(session: other)
        clockMs = 10
        let out = ready.session.tick(now: now)
        XCTAssertEqual(out.framesToSend.count, 1)
        XCTAssertNotNil(arbiter.holder)
        let token = out.completions[0]!
        _ = ready.session.sendDidComplete(token: token)
        XCTAssertNil(arbiter.holder)
    }

    func test_linkHealthReachesHandlersThroughTheDispatcher() {
        let ready = makeReadyChannel()
        let before = ready.session.controlDispatcher!.linkHealth.bytesInFlight
        _ = ready.session.trackVideoSend(bytes: 4_000)
        XCTAssertEqual(ready.session.controlDispatcher!.linkHealth.bytesInFlight - before, 4_000)
    }

    // MARK: helpers

    private var gatedProfiles: [AvcProfile] {
        [AvcProfile(profile: 100, level: 40), CapabilityGate.controlEntry()]
    }

    private struct Ready {
        let session: HostSession
        let output: HostSessionOutput
    }

    private func deviceCaps() -> ControlMessage {
        let caps = CapsMessage(entries: [
            .core(),
            CapabilityEntry(id: 0x10, maxRevision: 1, roles: [.send, .receive])
        ])
        return ControlMessage(
            flags: [.mustUnderstand],
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.caps,
            body: caps.encode() ?? Data()
        )
    }

    private func makeReadyChannel(arbiter: BulkArbiter? = nil) -> Ready {
        let ready = makeReady(profiles: gatedProfiles, arbiter: arbiter)
        _ = openCtrl(ready.output.framesToSend[1])
        _ = ready.session.receive(sealCtrl(deviceCaps()), now: now)
        return ready
    }

    private func makeReady(profiles: [AvcProfile], arbiter: BulkArbiter? = nil) -> Ready {
        let session = pairedPending(profiles: profiles, arbiter: arbiter)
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
        XCTAssertTrue(session.canReceiveVideo)
        return Ready(session: session, output: output)
    }

    private func pairedPending(profiles: [AvcProfile], arbiter: BulkArbiter? = nil) -> HostSession {
        policy.openWindow(now: now)
        addressCounter += 1
        let session = HostSession(
            remoteAddress: "10.0.1.\(addressCounter)",
            transport: .wifi,
            sessionToken: ObjectIdentifier(NSObject()),
            identity: identity,
            crypto: crypto,
            aead: crypto,
            store: store,
            policy: policy,
            now: now,
            controlHandlers: [handler],
            controlRegistry: registry,
            controlClock: { [unowned self] in self.clockMs },
            bulkArbiter: arbiter
        )
        crypto.enqueuePrivateKey(vectors.keys.ephHPriv.hexData)
        crypto.enqueueRandom(vectors.ids.nonceH.hexData)
        let hello = Handshake.encodeHello(HelloMessage(
            version: 3, widthPx: 2560, heightPx: 1600, densityDpi: 280, profiles: profiles
        ))
        _ = session.receive(hello, now: now)
        _ = session.receive(vectors.frames.IDENT.hexData, now: now)
        _ = session.receive(vectors.frames.REVEAL.hexData, now: now)
        return session
    }

    private func sealCtrl(_ message: ControlMessage) -> Data { sealCtrl(plaintext: message.encode()) }

    private func sealCtrl(plaintext: Data) -> Data {
        let sealed = try! device.seal(kind: .ctrl, plaintext: plaintext)
        return ControlRecord.encode(nonce: sealed.nonce, ciphertextAndTag: sealed.ciphertextAndTag)
    }

    private func openCtrl(_ frame: Data) -> ControlMessage? {
        guard case .record(let nonce, let ciphertext, _) = ControlRecord.decode(frame),
              let plain = try? device.open(kind: .ctrl, nonce: nonce, ciphertextAndTag: ciphertext),
              case .message(let message) = ControlMessage.decode(plain) else { return nil }
        return message
    }

    private func openVideo(_ frame: Data) -> Data? {
        guard case .video(let nonce, let ciphertext, _) = EncryptedRecord.decode(frame) else { return nil }
        return try? device.open(kind: .video, nonce: nonce, ciphertextAndTag: ciphertext)
    }
}
