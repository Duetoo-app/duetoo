import XCTest
@testable import DuetooCore

final class DeviceHubTests: XCTestCase {

    // MARK: - Message Encoding / Decoding

    func testFeatureStartRequestRoundTrip() {
        for feature in DeviceHubFeature.allCases {
            let req = FeatureStartRequest(requestId: 0x0102_0304, feature: feature)
            let encoded = req.encode()
            XCTAssertEqual(encoded.count, 5)
            XCTAssertEqual(FeatureStartRequest.decode(encoded), req)
            XCTAssertFalse(feature.title.isEmpty)
            XCTAssertFalse(feature.systemImage.isEmpty)
            XCTAssertEqual(feature.id, feature.rawValue)
        }
        // Invalid lengths & unknown feature id
        XCTAssertNil(FeatureStartRequest.decode(Data([0, 0, 0, 1])))
        XCTAssertNil(FeatureStartRequest.decode(Data([0, 0, 0, 1, 99])))
    }

    func testFeatureStartStatusRoundTripAndTruncation() {
        let status = FeatureStartStatus(
            requestId: 42,
            feature: .reverseCast,
            status: .awaitingPermission,
            detail: "Approve on MatePad"
        )
        let encoded = status.encode()
        XCTAssertEqual(FeatureStartStatus.decode(encoded), status)

        // Empty detail
        let empty = FeatureStartStatus(
            requestId: 7,
            feature: .extendDisplay,
            status: .started
        )
        XCTAssertEqual(FeatureStartStatus.decode(empty.encode()), empty)

        // Overlong UTF-8 detail is truncated cleanly on scalar boundary
        let longDetail = String(repeating: "é", count: 50) // 100 UTF-8 bytes
        let truncated = FeatureStartStatus(
            requestId: 9,
            feature: .notifications,
            status: .denied,
            detail: longDetail
        )
        let decoded = FeatureStartStatus.decode(truncated.encode())
        XCTAssertNotNil(decoded)
        XCTAssertLessThanOrEqual(decoded!.detail.utf8.count, FeatureStartStatus.maxDetailBytes)

        // Malformed bodies
        XCTAssertNil(FeatureStartStatus.decode(Data([0, 1, 2])))
        XCTAssertNil(FeatureStartStatus.decode(Data([0, 0, 0, 1, 99, 1, 0])))
        XCTAssertNil(FeatureStartStatus.decode(Data([0, 0, 0, 1, 1, 99, 0])))
        XCTAssertNil(FeatureStartStatus.decode(Data([0, 0, 0, 1, 1, 1, 5, 0x41])))
        XCTAssertNil(FeatureStartStatus.decode(Data([0, 0, 0, 1, 1, 1, 2, 0xFF, 0xFE])))
    }

    func testDeviceTelemetryRoundTripAndEdgeCases() {
        let tablet = DeviceTelemetry(
            formFactor: .tablet,
            batteryPercent: 84,
            isCharging: true,
            modelName: "Huawei MatePad Pro",
            screenWidthPx: 2560,
            screenHeightPx: 1600,
            orientation: .landscape
        )
        XCTAssertEqual(DeviceTelemetry.decode(tablet.encode()), tablet)

        let unknownBattery = DeviceTelemetry(
            formFactor: .phone,
            batteryPercent: nil,
            isCharging: false,
            modelName: "",
            screenWidthPx: 1080,
            screenHeightPx: 2400,
            orientation: .portrait
        )
        XCTAssertEqual(DeviceTelemetry.decode(unknownBattery.encode()), unknownBattery)

        // Legacy payload without trailing 5 display bytes still decodes cleanly
        let legacyBytes = Data([2, 84, 1, 3, 0x54, 0x61, 0x62])
        let legacy = DeviceTelemetry.decode(legacyBytes)
        XCTAssertEqual(
            legacy,
            DeviceTelemetry(
                formFactor: .tablet,
                batteryPercent: 84,
                isCharging: true,
                modelName: "Tab",
                screenWidthPx: 0,
                screenHeightPx: 0,
                orientation: .unknown
            )
        )

        // Clamping out-of-range battery values
        let clamped = DeviceTelemetry(
            formFactor: .unknown,
            batteryPercent: 150,
            isCharging: false,
            modelName: "Pixel"
        )
        XCTAssertEqual(clamped.batteryPercent, 100)

        // Malformed telemetry
        XCTAssertNil(DeviceTelemetry.decode(Data([1, 50])))
        XCTAssertNil(DeviceTelemetry.decode(Data([1, 101, 0, 0]))) // invalid battery > 100 and != 0xFF
        XCTAssertNil(DeviceTelemetry.decode(Data([1, 50, 0, 5, 0x41]))) // truncated model
        XCTAssertNil(DeviceTelemetry.decode(Data([1, 50, 0, 2, 0xFF, 0xFE]))) // invalid UTF-8
    }

    func testControlMessageFactories() {
        let reqMsg = DeviceHubMessages.featureStartRequest(
            FeatureStartRequest(requestId: 1, feature: .fileDrop)
        )
        XCTAssertEqual(reqMsg.capabilityId, ControlCapabilityId.deviceHub)
        XCTAssertEqual(reqMsg.messageType, DeviceHubMessageType.featureStartRequest)

        let statusMsg = DeviceHubMessages.featureStartStatus(
            FeatureStartStatus(requestId: 1, feature: .fileDrop, status: .started)
        )
        XCTAssertEqual(statusMsg.capabilityId, ControlCapabilityId.deviceHub)
        XCTAssertEqual(statusMsg.messageType, DeviceHubMessageType.featureStartStatus)

        let telMsg = DeviceHubMessages.deviceTelemetry(
            DeviceTelemetry(formFactor: .tablet, batteryPercent: 90, isCharging: false, modelName: "Tab")
        )
        XCTAssertEqual(telMsg.capabilityId, ControlCapabilityId.deviceHub)
        XCTAssertEqual(telMsg.messageType, DeviceHubMessageType.deviceTelemetry)
    }

    // MARK: - Handler & Dispatcher Integration

    func testDeviceHubHandlerDegradesBeforeNegotiation() {
        let registry = ControlPolicyRegistry()
        DeviceHubHandler.registerPolicy(in: registry)
        var receivedTelemetry: DeviceTelemetry?
        let handler = DeviceHubHandler(onTelemetry: { _, telemetry in
            receivedTelemetry = telemetry
        })
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: Data([0xAA, 0xBB]),
            permission: .control,
            registry: registry,
            handlers: [handler],
            clock: { 1_000 }
        )

        // Before negotiation: requestFeatureStart degrades gracefully and returns nil
        XCTAssertNil(handler.requestFeatureStart(.reverseCast, context: dispatcher))
        let telMsg = DeviceHubMessages.deviceTelemetry(
            DeviceTelemetry(formFactor: .phone, batteryPercent: 50, isCharging: false, modelName: "P")
        )
        XCTAssertEqual(handler.handle(telMsg, context: dispatcher), .handled)
        XCTAssertNil(receivedTelemetry)
    }

    func testDeviceHubHandlerNegotiatedFlow() {
        let env = makeNegotiatedDeviceHub()
        XCTAssertTrue(env.handler.negotiated)

        let reqId = env.handler.requestFeatureStart(.reverseCast, context: env.dispatcher)
        XCTAssertEqual(reqId, 1)
        let outbound = env.dispatcher.drainOutbound()
        XCTAssertEqual(outbound.count, 1)
        XCTAssertEqual(outbound[0].messageType, DeviceHubMessageType.featureStartRequest)

        let telemetry = DeviceTelemetry(
            formFactor: .tablet,
            batteryPercent: 84,
            isCharging: false,
            modelName: "Huawei MatePad Pro"
        )
        env.dispatcher.receive(DeviceHubMessages.deviceTelemetry(telemetry).encode())
        XCTAssertEqual(env.received.telemetry, telemetry)
        XCTAssertEqual(env.handler.latestTelemetry, telemetry)

        let status = FeatureStartStatus(
            requestId: 1,
            feature: .reverseCast,
            status: .awaitingPermission
        )
        env.dispatcher.receive(DeviceHubMessages.featureStartStatus(status).encode())
        XCTAssertEqual(env.received.status, status)
    }

    func testDeviceHubHandlerMalformedAndClose() {
        let env = makeNegotiatedDeviceHub()

        let badTel = ControlMessage(
            flags: [],
            capabilityId: ControlCapabilityId.deviceHub,
            messageType: DeviceHubMessageType.deviceTelemetry,
            streamId: 0,
            body: Data([0x01])
        )
        let badStatus = ControlMessage(
            flags: [],
            capabilityId: ControlCapabilityId.deviceHub,
            messageType: DeviceHubMessageType.featureStartStatus,
            streamId: 0,
            body: Data([0x01])
        )
        let unknownMsg = ControlMessage(
            flags: [],
            capabilityId: ControlCapabilityId.deviceHub,
            messageType: 0x0099,
            streamId: 0,
            body: Data()
        )
        XCTAssertEqual(env.handler.handle(badTel, context: env.dispatcher), .handled)
        XCTAssertEqual(env.handler.handle(badStatus, context: env.dispatcher), .handled)
        XCTAssertEqual(env.handler.handle(unknownMsg, context: env.dispatcher), .unsupportedType)

        env.handler.streamDidReset(streamId: 0, code: 0, origin: .remote)
        env.handler.stateDidChange(.policy(allowed: true), context: env.dispatcher)
        env.dispatcher.sessionDidClose()
        XCTAssertFalse(env.handler.negotiated)
        XCTAssertNil(env.handler.latestTelemetry)
    }

    private final class ReceivedBox {
        var telemetry: DeviceTelemetry?
        var status: FeatureStartStatus?
    }

    private struct NegotiatedEnv {
        let handler: DeviceHubHandler
        let dispatcher: ControlDispatcher
        let received: ReceivedBox
    }

    private func makeNegotiatedDeviceHub() -> NegotiatedEnv {
        let registry = ControlPolicyRegistry()
        DeviceHubHandler.registerPolicy(in: registry)
        let box = ReceivedBox()
        let handler = DeviceHubHandler(
            onTelemetry: { _, telemetry in box.telemetry = telemetry },
            onFeatureStatus: { _, status in box.status = status }
        )
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: Data([0xAA, 0xBB]),
            permission: .control,
            registry: registry,
            handlers: [handler],
            clock: { 1_000 }
        )
        dispatcher.start()
        _ = dispatcher.drainOutbound()
        let peerCaps = CapsMessage(entries: [
            .core(),
            CapabilityEntry(id: ControlCapabilityId.deviceHub, maxRevision: 1, roles: [.send, .receive])
        ])
        let capsMsg = ControlMessage(
            flags: .mustUnderstand,
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.caps,
            streamId: 0,
            body: peerCaps.encode()!
        )
        dispatcher.receive(capsMsg.encode())
        return NegotiatedEnv(handler: handler, dispatcher: dispatcher, received: box)
    }

    // MARK: - ControlDispatcher PING/PONG RTT Tracking

    func testControlDispatcherPingPongMeasuresRtt() {
        var now = 5_000
        let dispatcher = ControlDispatcher(
            side: .host,
            deviceId: Data([0x01]),
            permission: .control,
            registry: ControlPolicyRegistry(),
            handlers: [],
            clock: { now }
        )

        // Before ready, sendPing returns unavailable
        XCTAssertEqual(dispatcher.sendPing(), .unavailable(.notReady))
        XCTAssertNil(dispatcher.lastRttMs)

        // Become ready
        dispatcher.start()
        _ = dispatcher.drainOutbound()
        let peerCaps = ControlMessage(
            flags: .mustUnderstand,
            capabilityId: ControlCapabilityId.core,
            messageType: CoreMessageType.caps,
            streamId: 0,
            body: CapsMessage(entries: [.core()]).encode()!
        )
        dispatcher.receive(peerCaps.encode())

        // Send PING at t=5000
        XCTAssertEqual(dispatcher.sendPing(), .queued)
        let sent = dispatcher.drainOutbound()
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent[0].messageType, CoreMessageType.ping)
        let token = ControlCoreBody.token(sent[0].body)!

        // Receive PONG at t=5012 -> RTT = 12ms
        now = 5_012
        dispatcher.receive(ControlMessage.pong(token: token).encode())
        XCTAssertEqual(dispatcher.lastRttMs, 12)
    }
}

final class DeviceBezelMetricsTests: XCTestCase {
    func testDynamicPhoneAndTabletDimensions() {
        let phone = DeviceBezelMetrics.compute(
            formFactor: .phone,
            screenWidthPx: 1080,
            screenHeightPx: 2400,
            orientation: .portrait
        )
        XCTAssertTrue(phone.isPortrait)
        XCTAssertLessThan(phone.outerWidth, phone.outerHeight)
        XCTAssertLessThanOrEqual(phone.outerHeight, 148)

        let tablet = DeviceBezelMetrics.compute(
            formFactor: .tablet,
            screenWidthPx: 2560,
            screenHeightPx: 1600,
            orientation: .landscape
        )
        XCTAssertFalse(tablet.isPortrait)
        XCTAssertGreaterThan(tablet.outerWidth, tablet.outerHeight)
        XCTAssertLessThanOrEqual(tablet.outerWidth, 200)

        let rawRatio = DeviceBezelMetrics.resolvedAspectRatio(
            formFactor: .tablet,
            screenWidthPx: 1600,
            screenHeightPx: 2560,
            orientation: .unknown
        )
        XCTAssertEqual(rawRatio, 1600.0 / 2560.0, accuracy: 0.001)
    }

    func testFallbackAspectRatiosWhenDimensionsMissing() {
        let phonePortrait = DeviceBezelMetrics.resolvedAspectRatio(
            formFactor: .phone, screenWidthPx: 0, screenHeightPx: 0, orientation: .unknown
        )
        XCTAssertEqual(phonePortrait, 9.0 / 19.5, accuracy: 0.001)

        let phoneLand = DeviceBezelMetrics.resolvedAspectRatio(
            formFactor: .phone, screenWidthPx: 0, screenHeightPx: 0, orientation: .landscape
        )
        XCTAssertEqual(phoneLand, 19.5 / 9.0, accuracy: 0.001)

        let tabletLand = DeviceBezelMetrics.resolvedAspectRatio(
            formFactor: .tablet, screenWidthPx: 0, screenHeightPx: 0, orientation: .unknown
        )
        XCTAssertEqual(tabletLand, 16.0 / 10.0, accuracy: 0.001)

        let tabletPortrait = DeviceBezelMetrics.resolvedAspectRatio(
            formFactor: .tablet, screenWidthPx: 0, screenHeightPx: 0, orientation: .portrait
        )
        XCTAssertEqual(tabletPortrait, 10.0 / 16.0, accuracy: 0.001)
    }
}
