import XCTest
@testable import DuetooCore

final class CapabilitiesTests: XCTestCase {
    private var vectors: ControlVectors!

    override func setUpWithError() throws {
        vectors = try ControlVectors.load()
    }

    private func hello(_ profiles: [[Int]]) -> HelloMessage {
        HelloMessage(
            version: 3,
            widthPx: 1280,
            heightPx: 800,
            densityDpi: 240,
            profiles: profiles.map {
                AvcProfile(profile: UInt8($0[0]), level: UInt8($0[1]))
            }
        )
    }

    // MARK: HELLO sentinels (T-29-01)

    func test_helloSentinelEncodesAndDecodes() throws {
        let message = hello([[100, 31]])
        var withControl = message
        withControl.profiles.append(CapabilityGate.controlEntry())
        XCTAssertEqual(CapabilityGate.controlEntry(), AvcProfile(profile: 0x81, level: 1))

        let decoded = try XCTUnwrap(
            Handshake.decodeHello(Handshake.encodeHello(withControl)).message
        )

        XCTAssertEqual(CapabilityGate.helloControlRevision(decoded), 1)
    }

    func test_helloWithoutSentinelIsGateAbsent() {
        XCTAssertNil(CapabilityGate.helloControlRevision(hello([[100, 31]])))
    }

    func test_sentinelRevisionZeroIsAbsent() {
        XCTAssertNil(CapabilityGate.helloControlRevision(hello([[77, 40], [0x81, 0]])))
    }

    func test_fixtureHelloRowsMatchGate() throws {
        for row in vectors.rows("hello") {
            let decoded = try XCTUnwrap(
                Handshake.decodeHello(row.hex("helloHex")).message,
                row.str("name")
            )
            let revision = row["controlRevision"] as? Int
            XCTAssertEqual(
                CapabilityGate.helloControlRevision(decoded).map(Int.init),
                revision,
                row.str("name")
            )
            let kind: SessionKind = row.str("sessionKind") == "companion"
                ? .companion : .display
            XCTAssertEqual(
                CapabilityGate.helloSessionKind(decoded),
                kind,
                row.str("name")
            )
            let avc = (row["avcProfiles"] as? [[Int]] ?? []).map {
                AvcProfile(profile: UInt8($0[0]), level: UInt8($0[1]))
            }
            XCTAssertEqual(
                CapabilityGate.avcProfiles(from: decoded),
                avc,
                row.str("name")
            )
        }
    }

    func test_sessionKindIsCompanionOnlyForLevelOne() {
        for (level, expected) in [(1, SessionKind.companion), (0, .display),
                                  (2, .display), (255, .display)] {
            let message = hello([[100, 31], [0x82, level]])
            XCTAssertEqual(CapabilityGate.helloSessionKind(message), expected)
        }
        XCTAssertEqual(CapabilityGate.helloSessionKind(hello([[100, 31]])), .display)
    }

    func test_sessionKindIsIndependentOfControlSentinel() {
        let both = hello([[100, 31], [0x81, 1], [0x82, 1]])
        XCTAssertEqual(CapabilityGate.helloControlRevision(both), 1)
        XCTAssertEqual(CapabilityGate.helloSessionKind(both), .companion)
        let kindOnly = hello([[100, 31], [0x82, 1]])
        XCTAssertNil(CapabilityGate.helloControlRevision(kindOnly))
    }

    func test_codecNegotiationStripsEverySentinel() {
        let message = hello([
            [100, 31], [0x80, 1], [0x81, 1], [0x82, 1], [0x83, 1], [0xFF, 9]
        ])
        XCTAssertEqual(
            CodecNegotiation.avcProfiles(from: message),
            [AvcProfile(profile: 100, level: 31)]
        )
        XCTAssertTrue(CodecNegotiation.helloSupportsHevc(message))
    }

    // MARK: CAPS codec (T-29-03)

    func test_capsRoundTripMatchesFixtures() throws {
        for row in vectors.rows("capsValid") {
            let name = row.str("name")
            let decoded = try XCTUnwrap(CapsMessage.decode(row.hex("hex")), name)
            let expected = (row["entries"] as? [[String: Any]] ?? []).map {
                CapabilityEntry(
                    id: UInt16($0.int("id")),
                    maxRevision: UInt8($0.int("maxRevision")),
                    roles: CapabilityRoles(rawValue: UInt8($0.int("roles"))),
                    params: $0.hex("paramsHex")
                )
            }
            XCTAssertEqual(decoded.entries, expected, name)
            XCTAssertEqual(decoded.encode(), row.hex("hex"), name)
        }
    }

    func test_malformedCapsAreRejected() {
        for row in vectors.rows("capsMalformed") {
            XCTAssertNil(CapsMessage.decode(row.hex("hex")), row.str("name"))
        }
    }

    func test_encodeRefusesOutOfRangeEntries() {
        let empty = CapsMessage(entries: [])
        XCTAssertNil(empty.encode())
        let badParams = CapsMessage(entries: [
            CapabilityEntry(id: 16, maxRevision: 1, roles: [.send], params: Data(count: 17))
        ])
        XCTAssertNil(badParams.encode())
        let zeroRevision = CapsMessage(entries: [
            CapabilityEntry(id: 16, maxRevision: 0, roles: [.send], params: Data())
        ])
        XCTAssertNil(zeroRevision.encode())
    }

    func test_coreParamsRoundTrip() throws {
        let params = ControlCoreParams(
            connectionWindow: 262_144,
            streamWindow: 131_072,
            maxOpenStreams: 8
        )
        XCTAssertEqual(params, .defaults)
        XCTAssertEqual(params.encode().count, 9)
        XCTAssertEqual(ControlCoreParams.decode(params.encode()), params)
        XCTAssertNil(ControlCoreParams.decode(Data(count: 8)))
    }

    // MARK: negotiator (T-29-04)

    func test_negotiationVectors() throws {
        for row in vectors.rows("negotiation") {
            let name = row.str("name")
            let local = try XCTUnwrap(CapsMessage.decode(row.hex("localHex")), name)
            let peer = try XCTUnwrap(CapsMessage.decode(row.hex("peerHex")), name)
            let result = CapabilityNegotiator.negotiate(local: local, peer: peer)
            if let failure = row["failure"] as? String {
                guard case .failure(let reason) = result else {
                    return XCTFail("expected failure for \(name)")
                }
                XCTAssertEqual("\(reason)", failure, name)
                continue
            }
            let negotiation = try result.get()
            let expected = row["negotiated"] as? [[String: Any]] ?? []
            XCTAssertEqual(negotiation.capabilities.count, expected.count, name)
            for entry in expected {
                let id = UInt16(entry.int("id"))
                let got = try XCTUnwrap(negotiation.capabilities[id], name)
                XCTAssertEqual(Int(got.revision), entry.int("revision"), name)
                XCTAssertEqual(got.canSend, entry.bool("canSend"), name)
                XCTAssertEqual(got.canReceive, entry.bool("canReceive"), name)
                XCTAssertEqual(got.peerParams, entry.hex("peerParamsHex"), name)
            }
        }
    }

    func test_negotiationIsSymmetricAcrossRoleSwap() throws {
        let sendSide = CapsMessage(entries: [
            .core(),
            CapabilityEntry(id: 0x30, maxRevision: 2, roles: [.send], params: Data([1]))
        ])
        let receiveSide = CapsMessage(entries: [
            .core(),
            CapabilityEntry(id: 0x30, maxRevision: 1, roles: [.receive], params: Data([2]))
        ])
        let fromA = try CapabilityNegotiator.negotiate(local: sendSide, peer: receiveSide).get()
        let fromB = try CapabilityNegotiator.negotiate(local: receiveSide, peer: sendSide).get()
        XCTAssertEqual(fromA.capabilities[0x30]?.revision, 1)
        XCTAssertEqual(fromB.capabilities[0x30]?.revision, 1)
        XCTAssertEqual(fromA.capabilities[0x30]?.canSend, true)
        XCTAssertEqual(fromA.capabilities[0x30]?.canReceive, false)
        XCTAssertEqual(fromB.capabilities[0x30]?.canSend, false)
        XCTAssertEqual(fromB.capabilities[0x30]?.canReceive, true)
        XCTAssertEqual(fromA.capabilities[0x30]?.peerParams, Data([2]))
        XCTAssertEqual(fromB.capabilities[0x30]?.peerParams, Data([1]))
    }

    func test_usableMeansSendOrReceive() {
        let none = NegotiatedCapability(
            id: 1, revision: 1, canSend: false, canReceive: false, peerParams: Data()
        )
        let some = NegotiatedCapability(
            id: 1, revision: 1, canSend: false, canReceive: true, peerParams: Data()
        )
        XCTAssertFalse(none.isUsable)
        XCTAssertTrue(some.isUsable)
    }

    func test_registryIdsMatchSiblingSpecs() {
        XCTAssertEqual(ControlCapabilityId.core, 0x0001)
        XCTAssertEqual(ControlCapabilityId.fileTransfer, 0x0010)
        XCTAssertEqual(ControlCapabilityId.clipboard, 0x0011)
        XCTAssertEqual(ControlCapabilityId.notifications, 0x0020)
        XCTAssertEqual(ControlCapabilityId.reverseCast, 0x0030)
        XCTAssertEqual(ControlCapabilityId.debugSink, 0xFF01)
        XCTAssertEqual(ControlErrorCode.streamClosed, 0x000E)
        XCTAssertEqual(ControlErrorCode.notPermitted, 0x0004)
    }
}
