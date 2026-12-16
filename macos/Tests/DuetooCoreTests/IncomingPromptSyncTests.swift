import XCTest
@testable import DuetooCore

final class IncomingPromptSyncTests: XCTestCase {
    private let firstOwner = NSObject()
    private let secondOwner = NSObject()
    private var first: ObjectIdentifier { ObjectIdentifier(firstOwner) }
    private var second: ObjectIdentifier { ObjectIdentifier(secondOwner) }

    func test_newVisibleEntryIsShown() {
        XCTAssertEqual(
            IncomingPromptSync.action(visibleToken: first, lastEmittedToken: nil),
            .show
        )
    }

    func test_promotedEntryReplacesEmittedOne() {
        XCTAssertEqual(
            IncomingPromptSync.action(
                visibleToken: second,
                lastEmittedToken: first
            ),
            .show
        )
    }

    func test_sameVisibleEntryIsNotReEmitted() {
        XCTAssertEqual(
            IncomingPromptSync.action(
                visibleToken: first,
                lastEmittedToken: first
            ),
            .none
        )
    }

    func test_noLiveEntryDismissesStalePrompt() {
        XCTAssertEqual(
            IncomingPromptSync.action(
                visibleToken: nil,
                lastEmittedToken: first
            ),
            .dismiss
        )
    }

    func test_nothingVisibleNothingEmittedDoesNothing() {
        XCTAssertEqual(
            IncomingPromptSync.action(
                visibleToken: nil,
                lastEmittedToken: nil
            ),
            .none
        )
    }
}
