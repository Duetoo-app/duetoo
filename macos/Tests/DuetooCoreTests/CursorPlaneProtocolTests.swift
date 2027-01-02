import XCTest
@testable import DuetooCore

final class CursorPlaneProtocolTests: XCTestCase {
    func testEncodeDecodeRoundTripAndClamping() {
        let pkt = CursorPlanePacket(
            visible: true,
            shape: .pointingHand,
            normX: 0.75,
            normY: 0.25,
            seq: 42,
            sessionTag: 0xBEEF
        )
        let data = pkt.encode()
        XCTAssertEqual(data.count, CursorPlaneConstants.packetSize)

        let decoded = CursorPlanePacket.decode(data)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.visible, true)
        XCTAssertEqual(decoded?.shape, .pointingHand)
        XCTAssertEqual(decoded?.seq, 42)
        XCTAssertEqual(decoded?.sessionTag, 0xBEEF)
        XCTAssertEqual(decoded?.normX ?? -1, 0.75, accuracy: 0.0001)
        XCTAssertEqual(decoded?.normY ?? -1, 0.25, accuracy: 0.0001)

        // Clamping out-of-range coordinates
        let clamped = CursorPlanePacket(visible: false, normX: -0.5, normY: 1.8, seq: 1)
        XCTAssertEqual(clamped.normX, 0.0)
        XCTAssertEqual(clamped.normY, 1.0)
    }

    func testInvalidMagicAndShortPacketsReturnNil() {
        XCTAssertNil(CursorPlanePacket.decode(Data([0x00, 0x01, 0x02])))
        var bad = CursorPlanePacket(visible: true, normX: 0.5, normY: 0.5, seq: 1).encode()
        bad[0] = 0xFF
        XCTAssertNil(CursorPlanePacket.decode(bad))
    }

    func testWrapSafeSequenceOrdering() {
        XCTAssertTrue(CursorPlanePacket.isNewer(incoming: 2, lastAccepted: 1))
        XCTAssertFalse(CursorPlanePacket.isNewer(incoming: 1, lastAccepted: 2))
        XCTAssertFalse(CursorPlanePacket.isNewer(incoming: 2, lastAccepted: 2))
        XCTAssertTrue(CursorPlanePacket.isNewer(incoming: 0, lastAccepted: UInt32.max))
    }
}
