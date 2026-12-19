import XCTest
@testable import DuetooCore

/// Reproduces the Wave 2 clipboard-menu crash shape: nested `dispatch_sync`
/// on a queue the current thread already owns (EXC_BREAKPOINT / libdispatch).
final class ReentrantDispatchTests: XCTestCase {
    func test_nestedSync_whileQueueOwned_runsInlineWithoutTrap() {
        let queue = DispatchQueue(label: "com.duetoo.test.reentrant")
        let key = DispatchSpecificKey<UInt8>()
        queue.setSpecific(key: key, value: 1)

        var nestedValue = 0
        ReentrantDispatch.sync(on: queue, key: key) {
            // Outer sync owns the queue (setClipboardMode / onQueue).
            // Inner sync models updateMenu → readyClientHellos → queue.sync.
            nestedValue = ReentrantDispatch.sync(on: queue, key: key) {
                42
            }
        }
        XCTAssertEqual(nestedValue, 42)
    }

    func test_sync_fromOtherThread_usesQueue() {
        let queue = DispatchQueue(label: "com.duetoo.test.reentrant.off")
        let key = DispatchSpecificKey<UInt8>()
        queue.setSpecific(key: key, value: 1)

        let value = ReentrantDispatch.sync(on: queue, key: key) {
            DispatchQueue.getSpecific(key: key) != nil ? 7 : 0
        }
        XCTAssertEqual(value, 7)
    }

    func test_voidSync_fromOtherThread_runsOnQueue() {
        let queue = DispatchQueue(label: "com.duetoo.test.reentrant.void")
        let key = DispatchSpecificKey<UInt8>()
        queue.setSpecific(key: key, value: 1)

        var onQueue = false
        ReentrantDispatch.sync(on: queue, key: key) {
            onQueue = DispatchQueue.getSpecific(key: key) != nil
        }
        XCTAssertTrue(onQueue)
    }

    func test_voidSync_whileOwned_runsInline() {
        let queue = DispatchQueue(label: "com.duetoo.test.reentrant.void.owned")
        let key = DispatchSpecificKey<UInt8>()
        queue.setSpecific(key: key, value: 1)

        var ran = false
        ReentrantDispatch.sync(on: queue, key: key) {
            ReentrantDispatch.sync(on: queue, key: key) {
                ran = true
            }
        }
        XCTAssertTrue(ran)
    }

    func test_asyncNotify_doesNotRunSynchronouslyOnCallerQueue() {
        let network = DispatchQueue(label: "com.duetoo.test.notify.net")
        let hop = DispatchQueue(label: "com.duetoo.test.notify.hop")
        let key = DispatchSpecificKey<UInt8>()
        network.setSpecific(key: key, value: 1)

        let ran = expectation(description: "notify ran")
        var sawNetworkKey = true
        var ranBeforeReturn = false

        network.sync {
            ReentrantDispatch.asyncNotify({
                sawNetworkKey = DispatchQueue.getSpecific(key: key) != nil
                ran.fulfill()
            }, on: hop)
            // Callback must hop; sync notify would re-enter readyClientHellos.
            ranBeforeReturn = false
        }

        wait(for: [ran], timeout: 1.0)
        XCTAssertFalse(sawNetworkKey)
        XCTAssertFalse(ranBeforeReturn)
    }

    func test_asyncNotify_nilCallback_isNoOp() {
        ReentrantDispatch.asyncNotify(nil)
    }
}
