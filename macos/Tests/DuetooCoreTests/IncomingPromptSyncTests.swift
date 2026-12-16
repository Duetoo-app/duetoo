import XCTest
@testable import DuetooCore

final class IncomingPromptSyncTests: XCTestCase {
    private let first = ObjectIdentifier(NSObject())
    private let second = ObjectIdentifier(NSObject())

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
