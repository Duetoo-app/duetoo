import XCTest
@testable import DuetooCore

final class KeyedTouchCoalescerTests: XCTestCase {
    private func move(_ x: Double) -> TouchEvent {
        TouchEvent(type: .move, x: x, y: 0.5, pressure: 1)
    }

    private func event(_ type: TouchEvent.EventType, _ x: Double) -> TouchEvent {
        TouchEvent(type: type, x: x, y: 0.5, pressure: 1)
    }

    func test_movesFromDifferentDevicesAreNotMerged() {
        let coalescer = KeyedTouchCoalescer<String>()
        coalescer.add([move(0.1)], for: "A")
        coalescer.add([move(0.9)], for: "B")

        XCTAssertEqual(coalescer.drain(for: "A"), [move(0.1)])
        XCTAssertEqual(coalescer.drain(for: "B"), [move(0.9)])
    }

    func test_drainReturnsOnlyThatDevicesEvents() {
        let coalescer = KeyedTouchCoalescer<String>()
        coalescer.add([move(0.1)], for: "A")
        coalescer.add([move(0.9)], for: "B")

        XCTAssertEqual(coalescer.drain(for: "A"), [move(0.1)])
        XCTAssertEqual(coalescer.drain(for: "A"), [])
        XCTAssertEqual(coalescer.drain(for: "B"), [move(0.9)])
    }

    func test_perDeviceOrderingPreservedAndMovesCoalesce() {
        let coalescer = KeyedTouchCoalescer<String>()
        let sequence = [
            event(.down, 0.1), move(0.2), move(0.3), event(.up, 0.3),
            event(.scroll, 0.4),
        ]
        coalescer.add(sequence, for: "A")
        coalescer.add([move(0.8)], for: "B")

        XCTAssertEqual(
            coalescer.drain(for: "A"),
            [event(.down, 0.1), move(0.3), event(.up, 0.3), event(.scroll, 0.4)]
        )
    }

    func test_movesCoalesceAcrossAddsForSameDevice() {
        let coalescer = KeyedTouchCoalescer<String>()
        coalescer.add([move(0.1)], for: "A")
        coalescer.add([move(0.2)], for: "A")
        XCTAssertEqual(coalescer.drain(for: "A"), [move(0.2)])
    }

    func test_removeReleasesPerDeviceState() {
        let coalescer = KeyedTouchCoalescer<String>()
        coalescer.add([move(0.1)], for: "A")
        coalescer.add([move(0.2)], for: "B")
        XCTAssertEqual(coalescer.trackedKeyCount, 2)

        coalescer.remove("A")

        XCTAssertEqual(coalescer.trackedKeyCount, 1)
        XCTAssertEqual(coalescer.drain(for: "A"), [])
        XCTAssertEqual(coalescer.drain(for: "B"), [move(0.2)])
    }

    func test_drainOfUnknownKeyIsEmptyAndDoesNotTrackIt() {
        let coalescer = KeyedTouchCoalescer<String>()
        XCTAssertEqual(coalescer.drain(for: "ghost"), [])
        XCTAssertEqual(coalescer.trackedKeyCount, 0)
    }

    func test_emptyAddDoesNotTrackKey() {
        let coalescer = KeyedTouchCoalescer<String>()
        coalescer.add([], for: "A")
        XCTAssertEqual(coalescer.trackedKeyCount, 0)
    }

    func test_reconnectChurnDoesNotGrowState() {
        let coalescer = KeyedTouchCoalescer<Int>()
        for key in 0..<100 {
            coalescer.add([move(0.5)], for: key)
            _ = coalescer.drain(for: key)
            coalescer.remove(key)
        }
        XCTAssertEqual(coalescer.trackedKeyCount, 0)
    }
}
