import XCTest
@testable import DuetooCore

final class GestureInjectPolicyTests: XCTestCase {
    func test_leftDragWhenAlreadyDown() {
        let event = TouchEvent(type: .move, x: 0.2, y: 0.3, pressure: 1)
        XCTAssertEqual(
            GestureInjectPolicy.action(for: event, isDragging: true),
            .leftDrag
        )
        XCTAssertEqual(
            GestureInjectPolicy.action(for: event, isDragging: false),
            .mouseMoved
        )
    }

    func test_scrollAndPinchMapping() {
        let scroll = TouchEvent(type: .scroll, x: 0, y: -0.1, pressure: 1)
        XCTAssertEqual(
            GestureInjectPolicy.action(for: scroll, isDragging: false),
            .scroll(deltaY: -0.1)
        )
        XCTAssertEqual(GestureInjectPolicy.scrollWheelTicks(deltaY: -0.1), 5)

        let pinch = TouchEvent(type: .pinch, x: 0.5, y: 0.5, pressure: 0.05)
        XCTAssertEqual(
            GestureInjectPolicy.action(for: pinch, isDragging: false),
            .pinch(scaleDelta: 0.05)
        )
        XCTAssertEqual(GestureInjectPolicy.pinchWheelTicks(scaleDelta: 0.05), -4)
    }

    func test_rightClickActions() {
        let down = TouchEvent(type: .rightDown, x: 0.1, y: 0.2, pressure: 1)
        let up = TouchEvent(type: .rightUp, x: 0.1, y: 0.2, pressure: 1)
        XCTAssertEqual(
            GestureInjectPolicy.action(for: down, isDragging: false),
            .rightDown
        )
        XCTAssertEqual(
            GestureInjectPolicy.action(for: up, isDragging: true),
            .rightUp
        )
    }

    func test_hugeScrollDeltaDoesNotTrap() {
        let huge = Double(Float.greatestFiniteMagnitude)
        let ticks = GestureInjectPolicy.scrollWheelTicks(deltaY: huge)
        XCTAssertEqual(ticks, Int32.min)
        let neg = GestureInjectPolicy.scrollWheelTicks(deltaY: -huge)
        XCTAssertEqual(neg, Int32.max)
    }

    func test_infAdjacentPinchDoesNotTrap() {
        let nearInf = Double(Float.greatestFiniteMagnitude)
        let ticks = GestureInjectPolicy.pinchWheelTicks(scaleDelta: nearInf)
        XCTAssertEqual(ticks, Int32.min)
    }

    func test_negativeExtremeScrollClampedInParse() {
        var packet = Data([TouchEvent.EventType.scroll.rawValue])
        // x = 0, y = -Float.greatestFiniteMagnitude, pressure = 1
        packet.append(contentsOf: floatBE(0))
        packet.append(contentsOf: floatBE(-Float.greatestFiniteMagnitude))
        packet.append(contentsOf: floatBE(1))
        let parsed = TouchPackets.parse(packet)
        XCTAssertEqual(parsed.events.count, 1)
        let y = parsed.events[0].y
        XCTAssertLessThanOrEqual(abs(y), TouchPackets.maxScrollDelta)
        _ = GestureInjectPolicy.scrollWheelTicks(deltaY: y)
    }

    private func floatBE(_ value: Float) -> [UInt8] {
        var bits = value.bitPattern.bigEndian
        return withUnsafeBytes(of: &bits) { Array($0) }
    }
}
