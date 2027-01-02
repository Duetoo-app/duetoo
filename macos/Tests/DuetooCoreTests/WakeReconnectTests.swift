import XCTest
@testable import DuetooCore
import DuetooCrypto

final class WakeReconnectTests: XCTestCase {
    private let crypto = CryptoKitPairingProvider()

    func testSignedWakePacketVerifiesAndRejectsTamperingOrSkew() throws {
        let priv = crypto.generatePrivateKey()
        let pub = try crypto.publicKey(privateKey: priv)
        let deviceId = Data([0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88])
        let nowMs: Int64 = 1_800_000_000_000

        let packet = try WakeRequestPacket.signed(
            crypto: crypto,
            hostPrivateKey: priv,
            hostPublicKey: pub,
            hostName: "Mostafa's Mac",
            hostOs: .macos,
            hostIp: "192.168.1.42",
            hostPort: 45888,
            replyPort: 51234,
            targetDeviceId: deviceId,
            requestedMode: .companion,
            requestId: "req-1",
            timestampMs: nowMs
        )

        XCTAssertTrue(packet.verify(crypto: crypto, hostPublicKey: pub, nowMs: nowMs + 5_000))
        // Skew > 60s must fail
        XCTAssertFalse(packet.verify(crypto: crypto, hostPublicKey: pub, nowMs: nowMs + 61_000))

        // Different host public key must fail
        let otherPriv = crypto.generatePrivateKey()
        let otherPub = try crypto.publicKey(privateKey: otherPriv)
        XCTAssertFalse(packet.verify(crypto: crypto, hostPublicKey: otherPub, nowMs: nowMs))

        // Encoded JSON roundtrip + invalid base64url
        let encoded = try packet.encodedJSON()
        let decoded = try JSONDecoder().decode(WakeRequestPacket.self, from: encoded)
        XCTAssertEqual(decoded, packet)
        XCTAssertEqual(WakeRequestPacket.base64UrlDecode("QQ"), Data("A".utf8))
    }

    func testReplyPacketDecodesAckNackAndDecision() {
        let ackJson = Data("""
        {"v":1,"type":"wake_ack","request_id":"req-1","device_id":"1122","auto_approved":false}
        """.utf8)
        XCTAssertEqual(
            WakeReplyPacket.decode(from: ackJson),
            .ack(requestId: "req-1", deviceId: "1122", autoApproved: false)
        )

        let nackJson = Data("""
        {"v":1,"type":"wake_nack","request_id":"req-1","reason":"not_paired"}
        """.utf8)
        XCTAssertEqual(
            WakeReplyPacket.decode(from: nackJson),
            .nack(requestId: "req-1", reason: .notPaired)
        )

        let decisionJson = Data("""
        {"v":1,"type":"wake_decision","request_id":"req-1","decision":"forgotten"}
        """.utf8)
        XCTAssertEqual(
            WakeReplyPacket.decode(from: decisionJson),
            .decision(requestId: "req-1", decision: .forgotten)
        )

        // Invalid / unknown reply packets return nil
        XCTAssertNil(WakeReplyPacket.decode(from: Data("{}".utf8)))
        XCTAssertNil(WakeReplyPacket.decode(from: Data("""
        {"v":1,"type":"wake_nack","request_id":"r","reason":"unknown"}
        """.utf8)))
        XCTAssertNil(WakeReplyPacket.decode(from: Data("""
        {"v":1,"type":"wake_decision","request_id":"r","decision":"unknown"}
        """.utf8)))
        XCTAssertNil(WakeReplyPacket.decode(from: Data("""
        {"v":1,"type":"other","request_id":"r"}
        """.utf8)))
    }

    func testStateMachineHappyPathAndDeduplication() {
        var state: WakeReconnectState = .idle
        state = WakeReconnectStateMachine.reduce(state: state, event: .start(requestId: "r1"))
        XCTAssertEqual(state, .searching(requestId: "r1"))

        state = WakeReconnectStateMachine.reduce(state: state, event: .start(requestId: "r2"))
        XCTAssertEqual(state, .searching(requestId: "r1"))

        state = WakeReconnectStateMachine.reduce(
            state: state,
            event: .receivedAck(requestId: "stale", autoApproved: false)
        )
        XCTAssertEqual(state, .searching(requestId: "r1"))

        state = WakeReconnectStateMachine.reduce(
            state: state,
            event: .receivedAck(requestId: "r1", autoApproved: false)
        )
        XCTAssertEqual(state, .awaitingApproval(requestId: "r1"))

        state = WakeReconnectStateMachine.reduce(
            state: state,
            event: .receivedDecision(requestId: "r1", decision: .allow)
        )
        XCTAssertEqual(state, .connecting(requestId: "r1"))
        state = WakeReconnectStateMachine.reduce(state: state, event: .tcpConnected)
        XCTAssertEqual(state, .idle)
    }

    func testStateMachineEdgeCasesAndRecoveryStates() {
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(state: .searching(requestId: "r2"), event: .ackTimedOut(requestId: "r2")),
            .unreachable
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .searching(requestId: "r3"),
                event: .receivedNack(requestId: "r3", reason: .notPaired)
            ),
            .pairingReset
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .awaitingApproval(requestId: "r4"),
                event: .receivedDecision(requestId: "r4", decision: .declined)
            ),
            .declined
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .awaitingApproval(requestId: "r4"),
                event: .receivedDecision(requestId: "r4", decision: .forgotten)
            ),
            .forgottenByPeer
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .awaitingApproval(requestId: "r4"),
                event: .decisionTimedOut(requestId: "r4")
            ),
            .timedOut
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .searching(requestId: "r5"),
                event: .receivedAck(requestId: "r5", autoApproved: true)
            ),
            .connecting(requestId: "r5")
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .searching(requestId: "r6"),
                event: .usbAppNotInstalled(requestId: "r6")
            ),
            .appNotInstalled
        )
    }

    func testStateMachineBusyConnectTimeoutAndCancelBranches() {
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .searching(requestId: "r7"),
                event: .receivedNack(requestId: "r7", reason: .busy)
            ),
            .busyWithOtherHost
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(
                state: .connecting(requestId: "r8"),
                event: .connectTimedOut(requestId: "r8")
            ),
            .unreachable
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(state: .awaitingApproval(requestId: "r9"), event: .cancel),
            .idle
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(state: .idle, event: .decisionTimedOut(requestId: "r9")),
            .idle
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(state: .idle, event: .receivedDecision(requestId: "r9", decision: .allow)),
            .idle
        )
        XCTAssertEqual(
            WakeReconnectStateMachine.reduce(state: .idle, event: .receivedNack(requestId: "r9", reason: .busy)),
            .idle
        )
        XCTAssertNil(WakeReconnectState.idle.activeRequestId)
        XCTAssertFalse(WakeReconnectState.idle.isInFlight)
    }
}
