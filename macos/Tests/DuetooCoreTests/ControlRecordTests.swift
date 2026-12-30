import XCTest
@testable import DuetooCore

final class ControlRecordTests: XCTestCase {
    private var vectors: ControlVectors!
    private let crypto = ScriptedCrypto()

    override func setUpWithError() throws {
        vectors = try ControlVectors.load()
    }

    private func state(isHost: Bool) -> SessionCryptoState {
        SessionCryptoState(
            schedule: vectors.schedule(),
            aead: crypto,
            roleIsHost: isHost,
            confirmKeys: (Data(count: 32), Data(count: 32))
        )
    }

    private func blob(length: Int) -> Data {
        Data(count: length)
    }

    // MARK: outer framing (T-29-06)

    func test_encodeDecodeRoundTrip() throws {
        let nonce = Data(count: TransportCrypto.nonceSize)
        let ct = Data(repeating: 7, count: 26)
        let wire = ControlRecord.encode(nonce: nonce, ciphertextAndTag: ct)
        XCTAssertEqual(Array(wire.prefix(4)), Array("CTRL".utf8))
        XCTAssertEqual(
            ControlRecord.decode(wire),
            .record(nonce: nonce, ciphertextAndTag: ct, consumed: wire.count)
        )
    }

    func test_partialRecordsNeedMore() {
        XCTAssertEqual(ControlRecord.decode(Data()), .needMore)
        XCTAssertEqual(ControlRecord.decode(Data("CTR".utf8)), .needMore)
        XCTAssertEqual(ControlRecord.decode(Data("CTRL".utf8)), .needMore)
        let wire = ControlRecord.encode(nonce: blob(length: 12), ciphertextAndTag: blob(length: 40))
        XCTAssertEqual(ControlRecord.decode(wire.dropLast()), .needMore)
    }

    func test_lengthBoundaries() {
        func record(length: UInt32, payload: Int) -> Data {
            var data = Data("CTRL".utf8)
            data.append(contentsOf: withUnsafeBytes(of: length.bigEndian, Array.init))
            data.append(Data(count: payload))
            return data
        }
        XCTAssertEqual(ControlRecord.decode(record(length: 37, payload: 37)), .reject)
        guard case .record = ControlRecord.decode(record(length: 38, payload: 38)) else {
            return XCTFail("38 is the minimum")
        }
        guard case .record = ControlRecord.decode(record(length: 65_564, payload: 65_564)) else {
            return XCTFail("65,564 is the maximum")
        }
        XCTAssertEqual(ControlRecord.decode(record(length: 65_565, payload: 0)), .reject)
        XCTAssertEqual(ControlRecord.decode(record(length: 0xFFFF_FFFF, payload: 0)), .reject)
    }

    func test_oversizeLengthRejectsBeforeBufferingTheBody() {
        var data = Data("CTRL".utf8)
        data.append(contentsOf: [0x00, 0x10, 0x00, 0x00])
        XCTAssertEqual(ControlRecord.decode(data), .reject)
    }

    func test_otherMagicIsRejected() {
        XCTAssertEqual(ControlRecord.decode(Data("VIDF".utf8) + Data(count: 60)), .reject)
    }

    // MARK: AEAD (T-29-07, T-29-17)

    func test_hostToDeviceFixtureOpensInOrderOnDeviceState() throws {
        let device = state(isHost: false)
        for row in vectors.rows("hostToDevice") {
            let name = row.str("name")
            let wire = row.hex("wireHex")
            switch row.str("kind") {
            case "VIDF":
                guard case .video(let nonce, let ct, _) = EncryptedRecord.decode(wire) else {
                    return XCTFail(name)
                }
                let plain = try device.open(kind: .video, nonce: nonce, ciphertextAndTag: ct)
                XCTAssertEqual(plain, row.hex("plaintextHex"), name)
            case "CTRL":
                guard case .record(let nonce, let ct, _) = ControlRecord.decode(wire) else {
                    return XCTFail(name)
                }
                let plain = try device.open(kind: .ctrl, nonce: nonce, ciphertextAndTag: ct)
                XCTAssertEqual(plain, row.hex("plaintextHex"), name)
            default:
                guard case .frame(let frame, _) = AuthFrames.decode(wire),
                      let sealed = EncryptedRecord.decodeSealedDautPayload(frame.payload)
                else { return XCTFail(name) }
                let plain = try device.open(
                    kind: .control,
                    nonce: sealed.nonce,
                    ciphertextAndTag: sealed.ciphertextAndTag,
                    dautType: frame.type.rawValue
                )
                XCTAssertEqual(plain, row.hex("plaintextHex"), name)
            }
        }
    }

    func test_sealingReproducesTheFixtureBytes() throws {
        let host = state(isHost: true)
        let rows = vectors.rows("hostToDevice")
        _ = try host.seal(kind: .video, plaintext: rows[0].hex("plaintextHex"))
        let sealed = try host.seal(kind: .ctrl, plaintext: rows[1].hex("plaintextHex"))
        let wire = ControlRecord.encode(
            nonce: sealed.nonce,
            ciphertextAndTag: sealed.ciphertextAndTag
        )
        XCTAssertEqual(wire, rows[1].hex("wireHex"))
    }

    func test_deviceToHostFixtureOpensOnHostState() throws {
        let host = state(isHost: true)
        for row in vectors.rows("deviceToHost") {
            let wire = row.hex("wireHex")
            if row.str("kind") == "ETCH" {
                guard case .touch(let nonce, let ct, _) = EncryptedRecord.decode(wire) else {
                    return XCTFail("etch")
                }
                _ = try host.open(kind: .touch, nonce: nonce, ciphertextAndTag: ct)
            } else {
                guard case .record(let nonce, let ct, _) = ControlRecord.decode(wire) else {
                    return XCTFail("ctrl")
                }
                let plain = try host.open(kind: .ctrl, nonce: nonce, ciphertextAndTag: ct)
                XCTAssertEqual(plain, row.hex("plaintextHex"))
            }
        }
    }

    func test_ctrlRecordDoesNotOpenAsAnyOtherKind() throws {
        for other in [EncryptedRecordKind.video, .touch, .control] {
            let sender = state(isHost: true)
            let receiver = state(isHost: false)
            let sealed = try sender.seal(kind: .ctrl, plaintext: Data([1, 2, 3]))
            XCTAssertThrowsError(
                try receiver.open(
                    kind: other,
                    nonce: sealed.nonce,
                    ciphertextAndTag: sealed.ciphertextAndTag
                )
            )
        }
    }

    func test_otherKindsDoNotOpenAsCtrl() throws {
        for kind in [EncryptedRecordKind.video, .touch, .control] {
            let sender = state(isHost: true)
            let receiver = state(isHost: false)
            let sealed = try sender.seal(kind: kind, plaintext: Data([1, 2, 3]))
            XCTAssertThrowsError(
                try receiver.open(
                    kind: .ctrl,
                    nonce: sealed.nonce,
                    ciphertextAndTag: sealed.ciphertextAndTag
                )
            )
        }
    }

    func test_ctrlRecordIsBoundToItsDirection() throws {
        let sender = state(isHost: true)
        let sealed = try sender.seal(kind: .ctrl, plaintext: Data([1]))
        let reflected = state(isHost: true)
        XCTAssertThrowsError(
            try reflected.open(
                kind: .ctrl,
                nonce: sealed.nonce,
                ciphertextAndTag: sealed.ciphertextAndTag
            )
        )
    }

    func test_ctrlAadIsTagPlusDirection() {
        XCTAssertEqual(
            TransportCrypto.aad(kind: .ctrl, direction: .hostToDevice),
            Data("CTRL".utf8) + Data([0])
        )
        XCTAssertEqual(
            TransportCrypto.aad(kind: .ctrl, direction: .deviceToHost),
            Data("CTRL".utf8) + Data([1])
        )
    }

    func test_counterIsSharedAcrossRecordKinds() throws {
        let sender = state(isHost: true)
        let receiver = state(isHost: false)
        let video = try sender.seal(kind: .video, plaintext: Data([1]))
        let ctrl = try sender.seal(kind: .ctrl, plaintext: Data([2]))
        let video2 = try sender.seal(kind: .video, plaintext: Data([3]))
        XCTAssertThrowsError(
            try receiver.open(kind: .ctrl, nonce: ctrl.nonce, ciphertextAndTag: ctrl.ciphertextAndTag)
        )
        _ = try receiver.open(kind: .video, nonce: video.nonce, ciphertextAndTag: video.ciphertextAndTag)
        _ = try receiver.open(kind: .ctrl, nonce: ctrl.nonce, ciphertextAndTag: ctrl.ciphertextAndTag)
        _ = try receiver.open(kind: .video, nonce: video2.nonce, ciphertextAndTag: video2.ciphertextAndTag)
    }
}
