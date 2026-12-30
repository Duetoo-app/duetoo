import XCTest
@testable import DuetooCore

final class TestControlContext: ControlHandlerContext {
    let deviceId: Data
    var permission: DevicePermission
    var channelState: ControlChannelState = .ready
    var nowProvider: () -> Int
    var now: Int { nowProvider() }
    var linkHealth: ControlLinkHealth = .idle
    var sent: [ControlMessage] = []
    var closedStreams: [UInt32] = []
    var resetStreams: [(UInt32, UInt16)] = []
    var consumedBytes: [(UInt32, UInt32)] = []
    var grantedCredit: [(UInt32, UInt32)] = []
    private var nextStream: UInt32 = 2

    init(
        deviceId: Data,
        permission: DevicePermission = .control,
        now: @escaping () -> Int = { 1_000 }
    ) {
        self.deviceId = deviceId
        self.permission = permission
        self.nowProvider = now
    }

    func send(_ message: ControlMessage) -> ControlSendResult {
        sent.append(message)
        return .queued
    }

    func requestStream() -> UInt32 {
        let s = nextStream
        nextStream += 2
        return s
    }

    func closeStream(_ streamId: UInt32) {
        closedStreams.append(streamId)
    }

    func resetStream(_ streamId: UInt32, code: UInt16) {
        resetStreams.append((streamId, code))
    }

    func consumed(streamId: UInt32, bytes: UInt32) {
        consumedBytes.append((streamId, bytes))
    }

    func grantCredit(streamId: UInt32, bytes: UInt32) {
        grantedCredit.append((streamId, bytes))
    }
}

private final class TestMacNotificationCenter: MacNotificationCenter {
    var status: MacNotificationAuthorizationStatus = .authorized
    var authorizationRequests = 0
    var added: [MacNotificationRequest] = []
    var removed: [String] = []

    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        authorizationRequests += 1
        completion(status == .authorized)
    }

    func authorizationStatus() -> MacNotificationAuthorizationStatus { status }
    func add(_ request: MacNotificationRequest) { added.append(request) }
    func removeDelivered(ids: [String]) { removed.append(contentsOf: ids) }
    func deliveredIds() -> [String] { added.map(\.identifier) }
}

final class AndroidNotificationCoverageTests: XCTestCase {
    private let deviceId = Data(repeating: 0x55, count: 16)

    func test_nullMacNotificationCenter() {
        let center = NullMacNotificationCenter()
        XCTAssertEqual(center.authorizationStatus(), .denied)
        var granted: Bool?
        center.requestAuthorization { granted = $0 }
        XCTAssertEqual(granted, false)
        center.add(MacNotificationRequest(
            identifier: "id",
            threadIdentifier: "th",
            title: "t",
            subtitle: "s",
            body: "b",
            interruptionLevel: .passive
        ))
        center.removeDelivered(ids: ["id"])
        XCTAssertTrue(center.deliveredIds().isEmpty)
    }

    func test_deliveredLedger_evictionClearAndCount() {
        let ledger = DeliveredLedger()
        XCTAssertEqual(ledger.count(deviceId: deviceId), 0)
        for i in 1...UInt64(DeliveredLedger.maxEntriesPerDevice + 5) {
            ledger.record(
                deviceId: deviceId,
                notifId: i,
                identifier: "n-\(i)",
                contentHash: Data([UInt8(i & 0xFF)]),
                time: Int(i)
            )
        }
        XCTAssertEqual(ledger.count(deviceId: deviceId), DeliveredLedger.maxEntriesPerDevice)
        XCTAssertNil(ledger.entry(deviceId: deviceId, notifId: 1))
        XCTAssertNotNil(ledger.entry(deviceId: deviceId, notifId: 6))

        let cleared = ledger.clear(deviceId: deviceId)
        XCTAssertEqual(cleared.count, DeliveredLedger.maxEntriesPerDevice)
        XCTAssertEqual(ledger.count(deviceId: deviceId), 0)
    }

    func test_handler_descriptorDefaultsLifecycleAndSourceState() {
        let prefs = InMemoryNotificationPreferences()
        let center = TestMacNotificationCenter()
        let rateGuard = MacNotificationRateGuard(now: { 1_000 })
        let defaultHandler = AndroidNotificationHandler(
            preferences: prefs,
            center: center,
            rateGuard: rateGuard
        )
        let desc = defaultHandler.descriptor
        XCTAssertEqual(desc.id, ControlCapabilityId.notifications)
        XCTAssertEqual(desc.priority, .interactive)
        let decodedParams = AndroidNotificationParams.decode(desc.params)
        XCTAssertEqual(decodedParams?.maxIconBytes, AndroidNotificationHandler.maxIconBytes)

        let ctx = TestControlContext(deviceId: deviceId, permission: .viewOnly, now: { 1_000 })
        defaultHandler.sessionDidNegotiate(
            NegotiatedCapability(id: 0x0020, revision: 1, canSend: true, canReceive: true, peerParams: Data()),
            context: ctx
        )
        defaultHandler.streamDidReset(streamId: 1, code: 0, origin: .remote)
        defaultHandler.stateDidChange(.policy(allowed: true), context: ctx)
        defaultHandler.sessionDidClose(.peerEnded)

        XCTAssertEqual(
            defaultHandler.handle(
                ControlMessage(capabilityId: 0x0020, messageType: 0x77, body: Data()),
                context: ctx
            ),
            .unsupportedType
        )
    }

    func test_handler_sourceStateAskConsentAndBadMessages() {
        let prefs = InMemoryNotificationPreferences()
        let center = TestMacNotificationCenter()
        center.status = .notDetermined
        let record = TrustRecord(
            deviceId: deviceId,
            devicePub: Data(repeating: 1, count: 65),
            name: "Phone",
            permission: .viewOnly,
            createdAt: 1
        )
        var askedFor: Data?
        var avail: NotificationAvailabilityStatus = .usable
        let handler = AndroidNotificationHandler(
            preferences: prefs,
            center: center,
            rateGuard: MacNotificationRateGuard(now: { 1_000 }),
            deviceName: { _ in "Phone" },
            trustRecord: { _ in record },
            availability: { avail },
            onAskConsent: { askedFor = $0 }
        )
        let ctx = TestControlContext(deviceId: deviceId, permission: .viewOnly, now: { 1_000 })

        let activeBody = AndroidNotificationMessages.encodeSourceState(
            state: .active,
            contentMode: .full,
            flags: 0
        )
        _ = handler.handle(
            ControlMessage(capabilityId: 0x0020, messageType: AndroidNotificationMessageType.sourceState, body: activeBody),
            context: ctx
        )
        XCTAssertEqual(askedFor, deviceId)
        XCTAssertTrue(ctx.sent.contains { $0.messageType == AndroidNotificationMessageType.sinkState })

        ctx.sent.removeAll()
        let badTypes: [UInt16] = [
            AndroidNotificationMessageType.sourceState,
            AndroidNotificationMessageType.appInfo,
            AndroidNotificationMessageType.post,
            AndroidNotificationMessageType.remove,
            AndroidNotificationMessageType.syncEnd,
            AndroidNotificationMessageType.iconData
        ]
        for msgType in badTypes {
            _ = handler.handle(
                ControlMessage(capabilityId: 0x0020, messageType: msgType, streamId: 3, body: Data()),
                context: ctx
            )
        }
        let errorCount = ctx.sent.filter { $0.messageType == CoreMessageType.error }.count
        XCTAssertEqual(errorCount, badTypes.count)

        ctx.sent.removeAll()
        let badIconBody = AndroidNotificationMessages.encodeIconData(
            appId: 1,
            iconHash: Data(repeating: 0xAB, count: 8),
            format: AndroidNotificationMessages.iconFormatPng,
            png: Data([0x00, 0x01, 0x02, 0x03]),
            maxIconBytes: AndroidNotificationHandler.maxIconBytes
        )!
        _ = handler.handle(
            ControlMessage(capabilityId: 0x0020, messageType: AndroidNotificationMessageType.iconData, streamId: 5, body: badIconBody),
            context: ctx
        )
        XCTAssertTrue(ctx.sent.contains {
            $0.messageType == CoreMessageType.error &&
            ControlErrorBody.decode($0.body)?.code == AndroidNotificationErrorCode.iconInvalid
        })

        ctx.sent.removeAll()
        handler.setConsentOn(deviceId: deviceId, epoch: record.epoch, context: ctx)
        XCTAssertEqual(center.authorizationRequests, 1)
        XCTAssertEqual(
            AndroidNotificationMessages.decodeSinkState(ctx.sent.last!.body)?.0,
            .askPending
        )

        center.status = .denied
        ctx.sent.removeAll()
        handler.stateDidChange(.policy(allowed: true), context: ctx)
        XCTAssertEqual(
            AndroidNotificationMessages.decodeSinkState(ctx.sent.last!.body)?.0,
            .osDenied
        )

        ctx.sent.removeAll()
        handler.setConsentOff(deviceId: deviceId, epoch: record.epoch, context: ctx)
        XCTAssertEqual(
            AndroidNotificationMessages.decodeSinkState(ctx.sent.last!.body)?.0,
            .off
        )

        avail = .unusable
        ctx.sent.removeAll()
        handler.stateDidChange(.policy(allowed: true), context: ctx)
        XCTAssertEqual(
            AndroidNotificationMessages.decodeSinkState(ctx.sent.last!.body)?.0,
            .unavailable
        )
    }
}
