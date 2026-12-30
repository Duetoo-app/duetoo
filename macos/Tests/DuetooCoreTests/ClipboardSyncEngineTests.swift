import XCTest
@testable import DuetooCore

final class ClipboardSyncEngineTests: XCTestCase {
    private var nextId: UInt64 = 100

    private func engine(
        config: ClipboardSyncEngine.Config = .init(
            timing: ClipboardTiming(
                debounceMs: 300,
                maxWaitMs: 2_000,
                minSendIntervalMs: 500,
                inboundPerSecond: 5,
                inboundBurst: 10
            )
        ),
        permission: DevicePermission = .control
    ) -> ClipboardSyncEngine {
        ClipboardSyncEngine(
            config: config,
            permission: permission,
            clipIdGenerator: { [self] in
                defer { nextId += 1 }
                return nextId
            }
        )
    }

    private func ready(
        _ eng: ClipboardSyncEngine,
        local: ClipboardStateBits = [.sending, .accepting]
    ) {
        _ = eng.handle(.sessionReady(localState: local, peerMaxTextBytes: 32_000))
        _ = eng.handle(.peerState([.sending, .accepting]))
    }

    func test_baselineOnEnableSendsNothing() {
        let eng = engine()
        ready(eng)
        let cmds = eng.handle(
            .localChange(
                changeCount: 5,
                types: PasteboardTypeSnapshot(
                    types: [ClipboardPasteboardType.utf8PlainText]
                ),
                text: Data("secret".utf8),
                marker: nil,
                now: 0
            )
        )
        XCTAssertFalse(cmds.contains { if case .sendText = $0 { return true }; return false })
    }

    func test_debounceBurstProducesOneSend() {
        let eng = engine()
        ready(eng)
        _ = eng.handle(
            .localChange(
                changeCount: 1,
                types: .plain,
                text: Data("a".utf8),
                marker: nil,
                now: 0
            )
        )
        for i in 2...5 {
            _ = eng.handle(
                .localChange(
                    changeCount: i,
                    types: .plain,
                    text: Data("b\(i)".utf8),
                    marker: nil,
                    now: i * 40
                )
            )
        }
        let early = eng.handle(.tick(now: 200))
        XCTAssertFalse(early.contains { if case .sendText = $0 { return true }; return false })
        let sent = eng.handle(.tick(now: 200 + 300))
        guard case .sendText(_, _, let text)? =
            sent.compactMap({ cmd -> ClipboardCommand? in
                if case .sendText = cmd { return cmd }
                return nil
            }).first
        else {
            return XCTFail("expected one send")
        }
        XCTAssertEqual(text, Data("b5".utf8))
    }

    func test_maxWaitForcesSend() {
        let eng = engine()
        ready(eng)
        // Baseline
        _ = eng.handle(
            .localChange(
                changeCount: 1,
                types: .plain,
                text: Data("base".utf8),
                marker: nil,
                now: 0
            )
        )
        _ = eng.handle(
            .localChange(
                changeCount: 2,
                types: .plain,
                text: Data("x".utf8),
                marker: nil,
                now: 10
            )
        )
        // Keep changing inside debounce window but past max wait from pendingSince.
        _ = eng.handle(
            .localChange(
                changeCount: 3,
                types: .plain,
                text: Data("y".utf8),
                marker: nil,
                now: 1_900
            )
        )
        let sent = eng.handle(.tick(now: 2_020))
        XCTAssertTrue(sent.contains { if case .sendText = $0 { return true }; return false })
    }

    func test_ownChangeCountPreventsLoop() {
        let eng = engine()
        ready(eng)
        _ = eng.handle(
            .localChange(
                changeCount: 1,
                types: .plain,
                text: Data("base".utf8),
                marker: nil,
                now: 0
            )
        )
        _ = eng.handle(
            .writeCompleted(
                ClipboardWriteResult(newChangeCount: 9, readBackMatches: true),
                clipId: 7,
                text: Data("from-peer".utf8)
            )
        )
        let cmds = eng.handle(
            .localChange(
                changeCount: 9,
                types: .plain,
                text: Data("from-peer".utf8),
                marker: nil,
                now: 10
            )
        )
        XCTAssertEqual(cmds, [])
    }

    func test_contentEqualityDrops() {
        let eng = engine(
            config: ClipboardSyncEngine.Config(
                useOwnChangeCount: false,
                useOwnMarker: false
            )
        )
        ready(eng)
        _ = eng.handle(
            .localChange(
                changeCount: 1,
                types: .plain,
                text: Data("base".utf8),
                marker: nil,
                now: 0
            )
        )
        _ = eng.handle(
            .writeCompleted(
                ClipboardWriteResult(newChangeCount: 1, readBackMatches: true),
                clipId: 1,
                text: Data("same".utf8)
            )
        )
        let cmds = eng.handle(
            .localChange(
                changeCount: 2,
                types: .plain,
                text: Data("same".utf8),
                marker: nil,
                now: 10
            )
        )
        XCTAssertEqual(cmds, [.indicate(.skipped(.contentEqual))])
    }

    func test_clipIdDedupe() {
        let eng = engine()
        ready(eng)
        let first = eng.handle(
            .remoteText(
                clipId: 55,
                flags: 0,
                text: Data("a".utf8),
                streamId: 0,
                now: 0
            )
        )
        XCTAssertTrue(first.contains { if case .apply = $0 { return true }; return false })
        let second = eng.handle(
            .remoteText(
                clipId: 55,
                flags: 0,
                text: Data("a".utf8),
                streamId: 0,
                now: 100
            )
        )
        XCTAssertEqual(
            second,
            [.reply(clipId: 55, result: .duplicate, streamId: 0)]
        )
    }

    func test_conflictLocalWins() {
        let eng = engine()
        ready(eng)
        _ = eng.handle(
            .localChange(
                changeCount: 1,
                types: .plain,
                text: Data("base".utf8),
                marker: nil,
                now: 0
            )
        )
        _ = eng.handle(
            .localChange(
                changeCount: 2,
                types: .plain,
                text: Data("local".utf8),
                marker: nil,
                now: 10
            )
        )
        let remote = eng.handle(
            .remoteText(
                clipId: 9,
                flags: 0,
                text: Data("remote".utf8),
                streamId: 0,
                now: 50
            )
        )
        XCTAssertEqual(
            remote,
            [.reply(clipId: 9, result: .superseded, streamId: 0)]
        )
    }

    func test_inboundRateLimit() {
        let eng = engine(
            config: ClipboardSyncEngine.Config(
                timing: ClipboardTiming(inboundPerSecond: 5, inboundBurst: 2)
            )
        )
        ready(eng)
        _ = eng.handle(
            .remoteText(clipId: 1, flags: 0, text: Data("a".utf8), streamId: 0, now: 0)
        )
        _ = eng.handle(
            .remoteText(clipId: 2, flags: 0, text: Data("b".utf8), streamId: 0, now: 1)
        )
        let limited = eng.handle(
            .remoteText(clipId: 3, flags: 0, text: Data("c".utf8), streamId: 0, now: 2)
        )
        XCTAssertEqual(
            limited,
            [.reply(clipId: 3, result: .rateLimited, streamId: 0)]
        )
    }

    func test_indicatorEventsCarryNoText() {
        let event = ClipboardIndicatorEvent.synced(
            direction: .macToDevice,
            byteCount: 12
        )
        let line = ClipboardIndicatorCopy.line(for: event)
        XCTAssertFalse(line.contains("password"))
        XCTAssertTrue(line.contains("12"))
    }

    func test_noSendBeforePeerState() {
        let eng = engine()
        _ = eng.handle(
            .sessionReady(localState: [.sending], peerMaxTextBytes: 32_000)
        )
        _ = eng.handle(
            .localChange(
                changeCount: 1,
                types: .plain,
                text: Data("x".utf8),
                marker: nil,
                now: 0
            )
        )
        // baseline
        _ = eng.handle(
            .localChange(
                changeCount: 2,
                types: .plain,
                text: Data("y".utf8),
                marker: nil,
                now: 10
            )
        )
        let sent = eng.handle(.tick(now: 500))
        XCTAssertFalse(sent.contains { if case .sendText = $0 { return true }; return false })
    }
}

private extension PasteboardTypeSnapshot {
    static var plain: PasteboardTypeSnapshot {
        PasteboardTypeSnapshot(types: [ClipboardPasteboardType.utf8PlainText])
    }
}
