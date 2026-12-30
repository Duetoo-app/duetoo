import XCTest
@testable import DuetooCore

/// T-24-16
final class ReverseCastHandlerTests: XCTestCase {
    private let deviceId = Data(repeating: 7, count: 16)

    func test_negotiatedRequestDenyHasNoSideEffectsBeyondDecline() {
        let store = InMemoryCastConsentStore()
        store.save(
            deviceId: deviceId,
            epoch: TrustEpoch(rawValue: 1),
            consent: .denied
        )
        var effects: [(Data, [ReverseCastSession.Effect])] = []
        let handler = ReverseCastHandler(
            consentStore: store,
            hostParams: .init(decodeCodecMask: 1, maxPixels: 2_073_600),
            trustEpoch: { TrustEpoch(rawValue: 1) },
            onEffects: { id, e in effects.append((id, e)) }
        )
        ReverseCastHandler.registerPolicy(in: ControlPolicyRegistry())

        let registry = ControlPolicyRegistry()
        ReverseCastHandler.registerPolicy(in: registry)
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: deviceId,
            permission: .viewOnly,
            registry: registry,
            handlers: [handler],
            clock: { 0 }
        )
        dispatcher.start()
        _ = dispatcher.drainOutbound()

        let phoneParams = ReverseCastCapability.PhoneParams(
            codecMask: 1, maxPixels: 1000, maxFps: 30
        )
        let peer = CapsMessage(entries: [
            .core(),
            CapabilityEntry(
                id: 0x0030, maxRevision: 1, roles: .send,
                params: phoneParams.encode()
            )
        ])
        let caps = ControlMessage(
            flags: [.mustUnderstand],
            capabilityId: 1,
            messageType: CoreMessageType.caps,
            body: peer.encode() ?? Data()
        )
        dispatcher.receive(caps.encode())
        _ = dispatcher.drainOutbound()

        let request = ReverseCastMessages.request(
            streamId: 1,
            body: CastRequest(
                codecMask: 1,
                screenWidth: 1080,
                screenHeight: 1920,
                densityDpi: 400,
                sdkInt: 31
            )
        )
        dispatcher.receive(request.encode())
        let outbound = dispatcher.drainOutbound()
        XCTAssertFalse(outbound.isEmpty)
        // Denied consent should not open a window effect.
        let opened = effects.contains { pair in
            pair.1.contains { if case .openWindow = $0 { return true }; return false }
        }
        XCTAssertFalse(opened)
    }

    func test_sessionDidCloseReleases() {
        let handler = ReverseCastHandler(
            consentStore: InMemoryCastConsentStore(),
            hostParams: .init(decodeCodecMask: 1, maxPixels: 1000)
        )
        handler.sessionDidClose(.peerEnded)
        handler.sessionDidClose(.revoked)
    }

    func test_forgetClearsConsent() {
        let store = InMemoryCastConsentStore()
        store.save(
            deviceId: deviceId,
            epoch: TrustEpoch(rawValue: 1),
            consent: .allowed
        )
        let handler = ReverseCastHandler(
            consentStore: store,
            hostParams: .init(decodeCodecMask: 1, maxPixels: 1000),
            trustEpoch: { TrustEpoch(rawValue: 1) }
        )
        handler.clearConsent(deviceId: deviceId)
        XCTAssertEqual(
            store.load(deviceId: deviceId, epoch: TrustEpoch(rawValue: 1)),
            .unset
        )
    }
}
