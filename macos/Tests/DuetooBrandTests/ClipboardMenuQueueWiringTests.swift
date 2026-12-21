import XCTest

/// Guards the Wave 2 Spec 022 menu crash: status-menu Clipboard mode must not
/// call `onDeviceListChanged` synchronously while holding the network queue.
final class ClipboardMenuQueueWiringTests: XCTestCase {
    private var networkServerSource: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/Duetoo/NetworkServer.swift")
    }

    func test_setClipboardMode_notifiesDeviceListAsync() throws {
        let text = try String(contentsOf: networkServerSource, encoding: .utf8)
        guard let range = text.range(of: "func setClipboardMode(deviceId:") else {
            return XCTFail("setClipboardMode missing")
        }
        let after = text[range.lowerBound...]
        guard let end = after.range(of: "\n    func ") else {
            return XCTFail("could not bound setClipboardMode")
        }
        let body = String(after[..<end.lowerBound])
        XCTAssertTrue(
            body.contains("notifyDeviceList()"),
            "setClipboardMode must use notifyDeviceList (main.async hop)"
        )
        XCTAssertFalse(
            body.contains("onDeviceListChanged?()"),
            "sync onDeviceListChanged while onQueue re-enters readyClientHellos"
        )
    }

    func test_readyClientHellos_usesReentrantDispatch() throws {
        let text = try String(contentsOf: networkServerSource, encoding: .utf8)
        guard let range = text.range(of: "func readyClientHellos()") else {
            return XCTFail("readyClientHellos missing")
        }
        let after = text[range.lowerBound...]
        guard let end = after.range(of: "\n    func ") else {
            return XCTFail("could not bound readyClientHellos")
        }
        let body = String(after[..<end.lowerBound])
        XCTAssertTrue(
            body.contains("ReentrantDispatch.sync"),
            "readyClientHellos must use reentrant sync, not raw queue.sync"
        )
        XCTAssertFalse(
            body.contains("queue.sync"),
            "raw queue.sync traps when called from onQueue (clipboard menu)"
        )
    }

    func test_onQueue_and_notifyDeviceList_useReentrantDispatch() throws {
        let text = try String(contentsOf: networkServerSource, encoding: .utf8)
        XCTAssertTrue(
            text.contains("ReentrantDispatch.sync(on: queue, key: queueKey"),
            "onQueue must delegate to tested ReentrantDispatch.sync"
        )
        XCTAssertTrue(
            text.contains("ReentrantDispatch.asyncNotify(onDeviceListChanged)"),
            "notifyDeviceList must hop via ReentrantDispatch.asyncNotify"
        )
    }
}
