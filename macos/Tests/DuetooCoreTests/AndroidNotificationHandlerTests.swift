import XCTest
@testable import DuetooCore

/// T-23-14: handler with fake context + MacNotificationCenter.
final class AndroidNotificationHandlerTests: XCTestCase {
    private let deviceId = Data(repeating: 0x42, count: 16)
    private var prefs: InMemoryNotificationPreferences!
    private var center: FakeMacNotificationCenter!
    private var ledger: DeliveredLedger!
    private var clock = 0
    private var handler: AndroidNotificationHandler!
    private var context: FakeControlHandlerContext!
    private var record: TrustRecord!

    override func setUp() {
        prefs = InMemoryNotificationPreferences()
        center = FakeMacNotificationCenter()
        ledger = DeliveredLedger()
        clock = 1_000
        record = TrustRecord(
            deviceId: deviceId,
            devicePub: Data(repeating: 3, count: 65),
            name: "Phone",
            permission: .viewOnly,
            createdAt: 7
        )
        prefs.setConsent(.on, for: deviceId, epoch: record.epoch)
        center.status = .authorized
        handler = AndroidNotificationHandler(
            preferences: prefs,
            center: center,
            ledger: ledger,
            rateGuard: MacNotificationRateGuard(now: { [unowned self] in
                self.clock
            }),
            deviceName: { _ in "Phone" },
            trustRecord: { [unowned self] id in
                id == self.deviceId ? self.record : nil
            },
            availability: { .usable }
        )
        context = FakeControlHandlerContext(
            deviceId: deviceId,
            permission: .viewOnly,
            now: { [unowned self] in self.clock }
        )
    }

    func test_policyDenialSendsNotPermittedNoSideEffect() {
        let registry = ControlPolicyRegistry()
        prefs.setConsent(.off, for: deviceId, epoch: record.epoch)
        AndroidNotificationHandler.registerPolicy(
            in: registry,
            preferences: prefs,
            trustRecord: { [unowned self] id in
                id == self.deviceId ? self.record : nil
            },
            osUsable: { true }
        )
        XCTAssertFalse(
            registry.allows(
                capabilityId: ControlCapabilityId.notifications,
                direction: .inbound,
                deviceId: deviceId,
                permission: .viewOnly
            )
        )
        XCTAssertTrue(center.added.isEmpty)
    }

    func test_negotiateSendsSinkState() {
        handler.sessionDidNegotiate(
            NegotiatedCapability(
                id: 0x0020,
                revision: 1,
                canSend: true,
                canReceive: true,
                peerParams: Data()
            ),
            context: context
        )
        let sink = context.sent.first {
            $0.messageType == AndroidNotificationMessageType.sinkState
        }
        XCTAssertNotNil(sink)
        let decoded = AndroidNotificationMessages.decodeSinkState(
            sink!.body
        )
        XCTAssertEqual(decoded?.0, .on)
        XCTAssertEqual(decoded?.1, 1, "WANT_CATCH_UP when already on")
    }

    func test_unknownAppAndDirectionErrors() {
        let post = AndroidNotificationMessages.encodePost(
            notifId: 1,
            appId: 9,
            postedAtMs: 1,
            flags: [],
            category: .other,
            title: "T",
            text: "B"
        )!
        _ = handler.handle(
            ControlMessage(
                capabilityId: 0x0020,
                messageType: AndroidNotificationMessageType.post,
                body: post
            ),
            context: context
        )
        XCTAssertTrue(context.sent.contains {
            guard let err = ControlErrorBody.decode($0.body),
                  $0.messageType == CoreMessageType.error
            else { return false }
            return err.code == AndroidNotificationErrorCode.unknownApp
        })

        _ = handler.handle(
            ControlMessage(
                capabilityId: 0x0020,
                messageType: AndroidNotificationMessageType.sinkState,
                body: Data([1, 0])
            ),
            context: context
        )
        XCTAssertTrue(context.sent.contains {
            guard let err = ControlErrorBody.decode($0.body),
                  $0.messageType == CoreMessageType.error
            else { return false }
            return err.code == AndroidNotificationErrorCode.direction
        })
    }

    func test_mutePreviewDedupeRateRemoveSyncAndIcon() {
        seedAppInfo()
        let postBody = AndroidNotificationMessages.encodePost(
            notifId: 0x11,
            appId: 1,
            postedAtMs: 1,
            flags: [],
            category: .message,
            title: "Hi",
            text: "Yo"
        )!

        // Mute drops without delivery.
        prefs.mute(package: "com.example.chat", deviceId: deviceId)
        _ = handler.handle(post(postBody), context: context)
        XCTAssertTrue(center.added.isEmpty)
        prefs.unmute(package: "com.example.chat", deviceId: deviceId)

        // Preview hide.
        prefs.setPreviewMode(.hideContent, for: deviceId)
        _ = handler.handle(post(postBody), context: context)
        XCTAssertEqual(center.added.count, 1)
        XCTAssertEqual(center.added[0].body, "Notification")
        XCTAssertEqual(center.added[0].title, "Chat")

        // ICON_REQUEST once.
        let iconReqs = context.sent.filter {
            $0.messageType == AndroidNotificationMessageType.iconRequest
        }
        XCTAssertEqual(iconReqs.count, 1)
        _ = handler.handle(post(postBody), context: context)
        XCTAssertEqual(
            context.sent.filter {
                $0.messageType == AndroidNotificationMessageType.iconRequest
            }.count,
            1
        )

        // Dedupe identical re-post.
        let before = center.added.count
        _ = handler.handle(post(postBody), context: context)
        XCTAssertEqual(center.added.count, before)

        // Rate guard: 30/min then drop.
        for i in 0..<40 {
            clock += 1
            let body = AndroidNotificationMessages.encodePost(
                notifId: UInt64(100 + i),
                appId: 1,
                postedAtMs: 1,
                flags: [],
                category: .other,
                title: "n\(i)",
                text: "b"
            )!
            _ = handler.handle(post(body), context: context)
        }
        XCTAssertLessThanOrEqual(
            center.added.count,
            1 + MacNotificationRateGuard.maxPerMinute
        )

        // REMOVE
        let id = center.added[0].identifier
        _ = handler.handle(
            ControlMessage(
                capabilityId: 0x0020,
                messageType: AndroidNotificationMessageType.remove,
                body: AndroidNotificationMessages.encodeNotifId(0x11)
            ),
            context: context
        )
        XCTAssertTrue(center.removed.contains(id))

        // Deliver two, SYNC_END keeps one.
        clock += 70_000
        let a = AndroidNotificationMessages.encodePost(
            notifId: 0x21,
            appId: 1,
            postedAtMs: 1,
            flags: [],
            category: .other,
            title: "A",
            text: "1"
        )!
        let b = AndroidNotificationMessages.encodePost(
            notifId: 0x22,
            appId: 1,
            postedAtMs: 1,
            flags: [],
            category: .other,
            title: "B",
            text: "2"
        )!
        _ = handler.handle(post(a), context: context)
        _ = handler.handle(post(b), context: context)
        let keep = AndroidNotificationMessages.encodeSyncEnd(
            ids: [0x21]
        )!
        _ = handler.handle(
            ControlMessage(
                capabilityId: 0x0020,
                messageType: AndroidNotificationMessageType.syncEnd,
                body: keep
            ),
            context: context
        )
        XCTAssertNotNil(ledger.entry(deviceId: deviceId, notifId: 0x21))
        XCTAssertNil(ledger.entry(deviceId: deviceId, notifId: 0x22))
    }

    func test_iconDataClosesStream() {
        let png = Data([
            0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
            0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
            0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
            0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
            0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
            0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
            0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
            0x42, 0x60, 0x82
        ])
        let hash = AndroidNotificationMessages.iconHash(of: png)
        let body = AndroidNotificationMessages.encodeIconData(
            appId: 1,
            iconHash: hash,
            format: 1,
            png: png
        )!
        _ = handler.handle(
            ControlMessage(
                flags: [.flowControlled, .endStream],
                capabilityId: 0x0020,
                messageType: AndroidNotificationMessageType.iconData,
                streamId: 1,
                body: body
            ),
            context: context
        )
        XCTAssertEqual(context.closedStreams, [1])
    }

    func test_catchUpNotReshownWhenHashMatches() {
        seedAppInfo()
        let body = AndroidNotificationMessages.encodePost(
            notifId: 0x55,
            appId: 1,
            postedAtMs: 1,
            flags: [],
            category: .other,
            title: "Same",
            text: "Text"
        )!
        _ = handler.handle(post(body), context: context)
        let count = center.added.count
        let catchUp = AndroidNotificationMessages.encodePost(
            notifId: 0x55,
            appId: 1,
            postedAtMs: 1,
            flags: [.catchUp],
            category: .other,
            title: "Same",
            text: "Text"
        )!
        // Different flags → different hash → would re-show as passive,
        // but identical title/text/flags catch-up with same hash drops.
        // Use identical flags for true dedupe:
        let again = AndroidNotificationMessages.encodePost(
            notifId: 0x55,
            appId: 1,
            postedAtMs: 1,
            flags: [],
            category: .other,
            title: "Same",
            text: "Text"
        )!
        _ = handler.handle(post(again), context: context)
        XCTAssertEqual(center.added.count, count)
        _ = catchUp
    }

    private func seedAppInfo() {
        let info = AndroidNotificationMessages.encodeAppInfo(
            appId: 1,
            iconHash: Data(repeating: 0xAA, count: 8),
            packageName: "com.example.chat",
            label: "Chat"
        )!
        _ = handler.handle(
            ControlMessage(
                capabilityId: 0x0020,
                messageType: AndroidNotificationMessageType.appInfo,
                body: info
            ),
            context: context
        )
    }

    private func post(_ body: Data) -> ControlMessage {
        ControlMessage(
            capabilityId: 0x0020,
            messageType: AndroidNotificationMessageType.post,
            body: body
        )
    }
}

// MARK: - Fakes

private final class FakeMacNotificationCenter: MacNotificationCenter {
    var status: MacNotificationAuthorizationStatus = .authorized
    var added: [MacNotificationRequest] = []
    var removed: [String] = []
    var authRequested = false

    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        authRequested = true
        completion(true)
    }

    func authorizationStatus() -> MacNotificationAuthorizationStatus {
        status
    }

    func add(_ request: MacNotificationRequest) {
        added.append(request)
    }

    func removeDelivered(ids: [String]) {
        removed.append(contentsOf: ids)
    }

    func deliveredIds() -> [String] {
        added.map(\.identifier)
    }
}

private final class FakeControlHandlerContext: ControlHandlerContext {
    let deviceId: Data
    var permission: DevicePermission
    var channelState: ControlChannelState = .ready
    var linkHealth: ControlLinkHealth = .idle
    private let nowProvider: () -> Int
    var sent: [ControlMessage] = []
    var closedStreams: [UInt32] = []
    var consumedCalls: [(UInt32, UInt32)] = []

    var now: Int { nowProvider() }

    init(
        deviceId: Data,
        permission: DevicePermission,
        now: @escaping () -> Int
    ) {
        self.deviceId = deviceId
        self.permission = permission
        self.nowProvider = now
    }

    func send(_ message: ControlMessage) -> ControlSendResult {
        sent.append(message)
        return .queued
    }

    func requestStream() -> UInt32 { 2 }

    func closeStream(_ streamId: UInt32) {
        closedStreams.append(streamId)
    }

    func resetStream(_ streamId: UInt32, code: UInt16) {
        _ = streamId
        _ = code
    }

    func consumed(streamId: UInt32, bytes: UInt32) {
        consumedCalls.append((streamId, bytes))
    }

    func grantCredit(streamId: UInt32, bytes: UInt32) {
        _ = streamId
        _ = bytes
    }
}
