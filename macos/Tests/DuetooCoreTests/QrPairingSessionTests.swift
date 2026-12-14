import XCTest
@testable import DuetooCore
import DuetooCrypto

final class QrPairingSessionTests: XCTestCase {
    private var crypto: ScriptedCrypto!
    private var store: QrPairingSessionStore!
    private let now: UInt64 = 1_000_000_000_000
    private let qid = Data(repeating: 0xAA, count: 8)
    private let token = Data(repeating: 0xBB, count: 16)

    override func setUp() {
        crypto = ScriptedCrypto()
        store = QrPairingSessionStore(crypto: crypto)
    }

    func test_createIsActiveUntilDeadline() {
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        let session = store.create(now: now)
        XCTAssertEqual(session.qid, qid)
        XCTAssertEqual(session.qrToken, token)
        XCTAssertTrue(session.isActive(now: now))
        XCTAssertFalse(session.isActive(now: now + 91_000_000_000))
        XCTAssertEqual(store.peekActive(now: now)?.qid, qid)
    }

    func test_consumeOkIsSingleUse() {
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = store.create(now: now)
        switch store.consume(qid: qid, now: now) {
        case .ok(let consumed):
            XCTAssertEqual(consumed, token)
        default:
            XCTFail("expected ok")
        }
        XCTAssertEqual(store.consume(qid: qid, now: now), .expired)
        XCTAssertNil(store.peekActive(now: now))
    }

    func test_consumeWrongQidIsInvalid() {
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = store.create(now: now)
        XCTAssertEqual(
            store.consume(qid: Data(repeating: 0x01, count: 8), now: now),
            .invalid
        )
        // Original still active.
        XCTAssertNotNil(store.peekActive(now: now))
    }

    func test_consumeAfterDeadlineIsExpired() {
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = store.create(now: now)
        XCTAssertEqual(
            store.consume(qid: qid, now: now + 91_000_000_000),
            .expired
        )
        XCTAssertNil(store.active)
    }

    func test_invalidateClearsActive() {
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = store.create(now: now)
        store.invalidate()
        XCTAssertNil(store.active)
        XCTAssertEqual(store.consume(qid: qid, now: now), .expired)
    }

    func test_createReplacesPrevious() {
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = store.create(now: now)
        let qid2 = Data(repeating: 0xCC, count: 8)
        let token2 = Data(repeating: 0xDD, count: 16)
        crypto.enqueueRandom(qid2)
        crypto.enqueueRandom(token2)
        let next = store.create(now: now + 1)
        XCTAssertEqual(next.qid, qid2)
        XCTAssertEqual(store.consume(qid: qid, now: now + 1), .invalid)
        XCTAssertEqual(
            store.consume(qid: qid2, now: now + 1),
            .ok(token: token2)
        )
    }

    func test_peekActiveExpiresStale() {
        crypto.enqueueRandom(qid)
        crypto.enqueueRandom(token)
        _ = store.create(now: now)
        XCTAssertNil(store.peekActive(now: now + 91_000_000_000))
        XCTAssertNil(store.active)
    }
}
